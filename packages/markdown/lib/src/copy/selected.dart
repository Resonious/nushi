import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:markdown_view/src/copy/markers.dart';
import 'package:markdown_view/src/copy/match.dart';
import 'package:markdown_view/src/copy/slot_text.dart';
import 'package:markdown_view/src/copy/slots.dart';
import 'package:markdown_view/src/copy/write.dart';
import 'package:markdown_view/src/heal.dart';
import 'package:markdown_view/src/stream_marks.dart';

// What a selection holds of one drawn Markdown body, as Markdown. A body
// between the selection's two ends is copied as the text it was built
// from, never parsed (but a typed one whose newlines show as breaks,
// written so they stay breaks); a body that holds an end is parsed again
// with what it was built with, its laid-out paragraphs matched to that parse
// (matchSlots), the selection's ends read off them, and the part between
// written back (markdownOf). One that doesn't match is copied as shown by
// the caller, and a line is logged.

/// Writes a line to a log: what happened and its attributes. A copy
/// never puts the body's text in one (ADR 0038).
typedef CopyLog = void Function(String message, Map<String, String> attrs);

/// How many bodies copies as Markdown have parsed: only those holding an
/// end of their selection are; a test reads it to see that.
@visibleForTesting
int copyParses = 0;

/// What the selection holds of [source]'s body, as Markdown: '' when it
/// holds nothing of it, null when the body's paragraphs don't show its
/// parse (the caller copies it as shown; [log] gets a line saying so).
///
/// [before] and [after] say whether the selection goes on before the
/// body and after it, which only its caller can see. A body with both is
/// between the ends and copies its text whole (heal's marks out), but a
/// live message's healed tail, which is written from its parse so its
/// open fence is closed.
String? selectedMarkdown(
  RenderMarkdownSource source, {
  required bool before,
  required bool after,
  CopyLog? log,
}) {
  final between = before && after;
  if (between && source.kind != MarkdownSourceKind.tail) {
    // Its blank lines at either end are the gap to the next block.
    final text = unmarked(source.data)
        .replaceAll(openMark, '')
        .replaceFirst(_leadingBlankLines, '')
        .trimRight();
    // A body drawn with its newlines as breaks (a typed message, short)
    // is written from its parse when it has one, so each is a hard break;
    // as written, they would run together anywhere else.
    if (!source.config.lineBreaks || !_lineInside.hasMatch(text)) return text;
    copyParses++;
    final body = SlotText.of(source.data, source.config);
    // From before its first slot to past its last: every construct's
    // markers written.
    return markdownOf(body, 0, body.text.length).trim();
  }
  if (!between && !holdsSelection(source)) return '';
  copyParses++;
  final body = SlotText.of(source.data, source.config);
  final matches = matchSlots(source, body.slots);
  if (matches == null) {
    final c = source.config;
    log?.call('copy as Markdown fell back to as shown', {
      'kind': source.kind.name,
      'chars': '${source.data.length}',
      'slots': '${body.slots.length}',
      'streaming': '${c.streaming}',
      'files': '${c.files.length}',
      'chips': '${c.chips}',
      'headingMarks': '${c.headingMarks}',
    });
    return null;
  }
  final ends = _Ends();
  final chips = Set<md.Element>.identity();
  final index = Map<Slot, int>.identity();
  for (final (i, s) in body.slots.indexed) {
    index[s] = i;
  }
  for (final m in matches) {
    final at = body.at(index[m.slot]!, 0);
    switch (m.shown) {
      case final RenderParagraph p:
        _paragraph(p, m, at, ends, chips);
      case final RenderMarkdownAtom a:
        _atom(a, (m.slot as AtomSlot).element, body, ends);
    }
  }
  if (before) ends.start = 0;
  if (after) ends.end = body.text.length;
  final (start, end) = (ends.start, ends.end);
  if (start == null || end == null || start >= end) return '';
  return markdownOf(body, start, end, chip: chips.contains);
}

final _leadingBlankLines = RegExp(r'^(?:[ \t]*\n)+');

/// A newline with text on both sides: one a typed body draws as a break.
final _lineInside = RegExp(r'[^\n]\n[ \t]*[^\s]');

/// Whether any selectable text under [o] is selected.
bool holdsSelection(RenderObject o) {
  if (o is RenderParagraph) {
    if (_selectedRanges(o).isNotEmpty) return true;
  }
  var found = false;
  o.visitChildren((c) => found = found || holdsSelection(c));
  return found;
}

/// The selection's two ends in a body's [SlotText], as they're found.
class _Ends {
  int? start;
  int? end;

  void take(int a, int b) {
    start = start == null ? a : min(start!, a);
    end = end == null ? b : max(end!, b);
  }
}

/// [p]'s selected ranges, in its text.
List<TextSelection> _selectedRanges(RenderParagraph p) {
  final length = p.text.toPlainText(includeSemanticsLabels: false).length;
  // The only way to a paragraph's selection from outside it.
  // ignore: invalid_use_of_visible_for_testing_member
  return p.selections.where((s) => !s.isCollapsed && s.end <= length).toList();
}

/// The first and past the last selected character of [p]'s [text]; a
/// widget in the line (its placeholder) is selected when anything under
/// it is. Null when none is.
(int, int)? _selectedOf(RenderParagraph p, String text) {
  int? a;
  int? b;
  void take(int s, int e) {
    a = a == null ? s : min(a!, s);
    b = b == null ? e : max(b!, e);
  }

  for (final r in _selectedRanges(p)) {
    take(r.start, r.end);
  }
  final widgets = <RenderObject>[];
  p.visitChildren(widgets.add);
  var w = 0;
  for (var i = 0; i < text.length && w < widgets.length; i++) {
    if (text[i] != placeholder) continue;
    if (holdsSelection(widgets[w++])) take(i, i + 1);
  }
  final (s, e) = (a, b);
  return s == null || e == null ? null : (s, e);
}

/// What's selected of [p], matched in [m], taken into [ends] as offsets
/// of the body's text from [at], where its slot starts. A link drawn as a
/// chip is one placeholder in the line and its text in the body's:
/// taken whole, and added to [chips].
void _paragraph(
  RenderParagraph p,
  SlotMatch m,
  int at,
  _Ends ends,
  Set<md.Element> chips,
) {
  final text = p.text.toPlainText(includeSemanticsLabels: false);
  final slot = m.slot;
  if (slot is! RunSlot) {
    if (_selectedOf(p, text) case (final a, final b)) {
      ends.take(at + a, at + b);
    }
    return;
  }
  // Each segment's start in the body's text, and whether it's a chip.
  final starts = <int>[];
  final isChip = <bool>[];
  var offset = at;
  for (final (k, s) in slot.segments.indexed) {
    starts.add(offset);
    final (from, to) = m.spans[k];
    final chip =
        s is ChipSegment && to - from == 1 && text[from] == placeholder;
    if (chip) chips.add(s.element);
    isChip.add(chip);
    offset += s.shown.length;
  }
  final selected = _selectedOf(p, text);
  if (selected == null) return;
  final (a, b) = selected;
  int? start;
  int? end;
  for (final (k, s) in slot.segments.indexed) {
    final (from, to) = m.spans[k];
    final length = s.shown.length;
    if (start == null && from <= a && a < to) {
      start = isChip[k] ? starts[k] : starts[k] + a - from;
    }
    if (from < b && b <= to) {
      end = isChip[k] ? starts[k] + length : starts[k] + b - from;
    }
  }
  if (start != null && end != null) ends.take(start, end);
}

/// What's selected under [atom], which draws [element] of the body's
/// parse: in a code block's code, those characters of it as written;
/// anything else of it, all of it and the separator on that side, so the
/// copy reaches out of it (a diagram's picture or words, an image).
void _atom(
  RenderMarkdownAtom atom,
  md.Element element,
  SlotText body,
  _Ends ends,
) {
  final x = body.extentOf(element)!;
  final code = element.tag == 'pre' ? body.codeOf(element) : null;
  RenderMarkdownCodeText? codeText;
  void find(RenderObject o) {
    if (o is RenderMarkdownCodeText && o.code == code) codeText ??= o;
    if (codeText == null) o.visitChildren(find);
  }

  if (code != null) atom.visitChildren(find);
  final shown = codeText == null ? null : _codeSelected(codeText!);
  if (shown == null || !shown.ok) {
    // No code drawn as written: the block, whole.
    if (holdsSelection(atom)) ends.take(x.start - 1, x.end + 1);
    return;
  }
  final range = shown.range;
  if (range == null) {
    // Only words drawn with the code (a diagram's): the block, whole.
    if (holdsSelection(atom)) ends.take(x.start - 1, x.end + 1);
    return;
  }
  ends.take(x.start + range.$1, x.start + range.$2);
  // Words drawn with the code too: those above it reach out before it,
  // those below after it.
  var above = true;
  void visit(RenderObject o) {
    if (identical(o, codeText)) {
      above = false;
      return;
    }
    if (o is RenderParagraph) {
      if (o.registrar == null || _selectedOf(o, _plain(o)) == null) return;
      if (above) {
        ends.take(x.start - 1, x.start);
      } else {
        ends.take(x.end, x.end + 1);
      }
      return;
    }
    o.visitChildren(visit);
  }

  atom.visitChildren(visit);
}

String _plain(RenderParagraph p) =>
    p.text.toPlainText(includeSemanticsLabels: false);

/// What [_codeSelected] found: `ok` when the paragraphs show the code (its
/// tabs as four spaces, its lines in order), and the selected range of
/// the code as written, or null for none.
typedef _Code = ({bool ok, (int, int)? range});

/// The selected part of [mark]'s code, as offsets of the code as written.
_Code _codeSelected(RenderMarkdownCodeText mark) {
  final paragraphs = <RenderParagraph>[];
  void visit(RenderObject o) {
    if (o is RenderParagraph) return paragraphs.add(o);
    o.visitChildren(visit);
  }

  mark.visitChildren(visit);
  final code = mark.code;
  final texts = paragraphs.map(_plain).toList();
  if (texts.join('\n') != code.replaceAll('\t', '    ')) {
    return (ok: false, range: null);
  }
  int? a;
  int? b;
  var base = 0;
  for (final (i, p) in paragraphs.indexed) {
    if (_selectedOf(p, texts[i]) case (final s, final e)) {
      a ??= base + s;
      b = base + e;
    }
    base += texts[i].length + 1;
  }
  final (s, e) = (a, b);
  if (s == null || e == null) return (ok: true, range: null);
  // Each shown character's offset in the code: a tab shows as four.
  final codeAt = <int>[];
  for (var j = 0; j < code.length; j++) {
    for (var k = 0; k < (code[j] == '\t' ? 4 : 1); k++) {
      codeAt.add(j);
    }
  }
  return (ok: true, range: (codeAt[s], codeAt[e - 1] + 1));
}
