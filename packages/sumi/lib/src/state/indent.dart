import 'dart:math';

import 'package:meta/meta.dart';
import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/line_ending.dart';
import 'package:sumi/src/text/long_line.dart';
import 'package:sumi/src/text/pos.dart';
import 'package:sumi/src/text/tree.dart';

/// How a file indents: tabs, or spaces of a [width].
@immutable
final class IndentUnit {
  /// Tabs; [width] 0.
  const new tabs() : tabs = true, width = 0;

  /// Spaces, [width] of them a step.
  const new spaces(this.width) : tabs = false;

  /// The file's unit: tabs when more lines start with a tab than with
  /// spaces; else spaces of the step lines most often indent by from one
  /// line to the next (2, 3, 4 or 8, VS Code's detectIndentation, as the
  /// app's `indents()` does today, NU/app/lib/editor/indent_guides.dart:28-37),
  /// else spaces([tabSize]). A tie between tabs and spaces takes spaces.
  /// O(lines), once per base. This is the only detector: the app passes
  /// `IndentUnit.tabs()` only for its file-name rule (Makefile, *.mk, Go:
  /// T1), otherwise null.
  ///
  /// Steps are counted between lines indented with spaces only: a blank
  /// line, or one whose indent holds a tab, is passed over, so a stray
  /// tab-indented line does not decide a space file's step.
  // A.13.1 fixes detect as a static method beside the two constructors.
  // ignore: prefer_constructors_over_static_methods
  static IndentUnit detect(CodeDocument doc, {required int tabSize}) {
    var tabbed = 0;
    var spaced = 0;
    var previous = 0;
    final steps = <int, int>{};
    for (final leaf in leavesFrom(doc.tree)) {
      for (final entry in leaf.entries) {
        final (:units, :hasTab) = _indentOf(entryChunks(entry));
        if (units < 0) continue;
        final first = entryChunks(entry).first;
        if (units > 0 && first.codeUnitAt(0) == _tab) tabbed++;
        if (units > 0 && first.codeUnitAt(0) == _space) spaced++;
        if (hasTab) continue;
        if (units > previous) {
          steps.update(units - previous, (k) => k + 1, ifAbsent: () => 1);
        }
        previous = units;
      }
    }
    if (tabbed > spaced) return const IndentUnit.tabs();
    var unit = tabSize;
    var most = 0;
    for (final u in const [2, 3, 4, 8]) {
      final k = steps[u] ?? 0;
      if (k > most || k == most && k > 0 && u == tabSize) {
        most = k;
        unit = u;
      }
    }
    return IndentUnit.spaces(unit);
  }

  /// Whether the unit is a tab.
  final bool tabs;

  /// Spaces a step; 0 for tabs.
  final int width;

  /// One step as text: `\t`, or [width] spaces.
  String get text => tabs ? '\t' : ' ' * width;

  @override
  bool operator ==(Object other) =>
      other is IndentUnit && other.tabs == tabs && other.width == width;

  @override
  int get hashCode => Object.hash(tabs, width);

  @override
  String toString() => tabs ? 'IndentUnit.tabs()' : 'IndentUnit.spaces($width)';
}

const _space = 0x20;
const _tab = 0x09;

/// A line's leading spaces and tabs in units, and whether a tab is among
/// them; units -1 when the line holds nothing else (blank). Reads the
/// line's chunks in order, never joining them.
({int units, bool hasTab}) _indentOf(List<String> chunks) {
  var units = 0;
  var hasTab = false;
  for (final chunk in chunks) {
    for (var i = 0; i < chunk.length; i++) {
      final c = chunk.codeUnitAt(i);
      if (c == _tab) {
        hasTab = true;
      } else if (c != _space) {
        return (units: units + i, hasTab: hasTab);
      }
    }
    units += chunk.length;
  }
  return (units: -1, hasTab: hasTab);
}

/// Units of leading whitespace on [line]: spaces and tabs, or only spaces
/// when [spacesOnly]; the whole line when it holds nothing else. Reads
/// the line's chunks, never joining them.
int leadingWhitespace(CodeDocument doc, int line, {bool spacesOnly = false}) {
  var units = 0;
  for (final chunk in doc.lineChunks(line)) {
    for (var i = 0; i < chunk.length; i++) {
      final c = chunk.codeUnitAt(i);
      if (c != _space && (spacesOnly || c != _tab)) return units + i;
    }
    units += chunk.length;
  }
  return units;
}

/// The first and last lines [range] covers, less a last line it reaches
/// only at column 0 (T3).
(int, int) coveredLines(CodeDocument doc, CodeRange range) {
  final first = doc.posAt(range.start).line;
  final end = doc.posAt(range.end);
  final last = end.line > first && end.column == 0 ? end.line - 1 : end.line;
  return (first, last);
}

/// Tab (T3), the body of `indentLines`.
Transaction indentBy(CodeState s, IndentUnit unit) {
  final doc = s.doc;
  final r = s.selection.primary;
  final text = unit.text;
  final a = doc.posAt(r.start);
  final b = doc.posAt(r.end);
  final whole = a.column == 0 && b.column == doc.lineLength(b.line);
  if (a.line == b.line && (r.isEmpty || !whole)) {
    return s.update(
      changes: ChangeSet([Change(r.start, r.end, text)], doc.length),
      selection: CodeSelection.caret(r.start + text.length),
      event: EditEvent.type,
      scrollIntoView: true,
    );
  }
  final (first, last) = coveredLines(doc, r.range);
  final changes = [
    for (var line = first; line <= last; line++)
      Change(doc.lineStart(line), doc.lineStart(line), text),
  ];
  int moved(int offset) {
    final line = doc.posAt(offset).line;
    if (line < first) return offset;
    return offset + (min(line, last) - first + 1) * text.length;
  }

  return s.update(
    changes: ChangeSet(changes, doc.length),
    selection: CodeSelection.single(
      SelectionRange(moved(r.anchor), moved(r.head)),
    ),
    event: EditEvent.indent,
    scrollIntoView: true,
  );
}

/// ⇧Tab (T4), the body of `outdentLines`.
Transaction? outdentBy(CodeState s, IndentUnit unit, int tabSize) {
  final doc = s.doc;
  final r = s.selection.primary;
  final (first, last) = coveredLines(doc, r.range);
  final most = unit.tabs ? tabSize : unit.width;
  final cuts = <int>[];
  final changes = <Change>[];
  for (var line = first; line <= last; line++) {
    final chunk = doc.lineChunks(line).first;
    final cut = chunk.isNotEmpty && chunk.codeUnitAt(0) == _tab
        ? 1
        : min(most, leadingWhitespace(doc, line, spacesOnly: true));
    cuts.add(cut);
    if (cut > 0) {
      final start = doc.lineStart(line);
      changes.add(Change(start, start + cut, ''));
    }
  }
  if (changes.isEmpty) return null;
  int moved(int offset) {
    final pos = doc.posAt(offset);
    var gone = 0;
    for (var line = first; line <= last && line < pos.line; line++) {
      gone += cuts[line - first];
    }
    if (pos.line <= last) gone += min(pos.column, cuts[pos.line - first]);
    return offset - gone;
  }

  return s.update(
    changes: ChangeSet(changes, doc.length),
    selection: CodeSelection.single(
      SelectionRange(moved(r.anchor), moved(r.head)),
    ),
    event: EditEvent.outdent,
    scrollIntoView: true,
  );
}

/// Return (T5), the body of `insertNewlineAndIndent`.
Transaction? newlineWithIndent(CodeState s, IndentUnit indent) {
  if (s.isComposing) return null;
  final doc = s.doc;
  final r = s.selection.primary;
  final a = doc.posAt(r.start);
  final b = doc.posAt(r.end);
  final start = doc.lineStart(a.line);
  final lead = doc.slice(
    start,
    start + min(leadingWhitespace(doc, a.line), a.column),
  );
  final before = a.column > 0 ? doc.slice(r.start - 1, r.start) : '';
  final after = b.column < doc.lineLength(b.line)
      ? doc.slice(r.end, r.end + 1)
      : '';
  final between = before.isNotEmpty && _closers[before] == after;
  final ending = splitEnding(doc, b.line);
  final insert = between ? '\n$lead${indent.text}\n$lead' : '\n$lead';
  final caret = r.start + 1 + lead.length + (between ? indent.text.length : 0);
  return s.update(
    changes: ChangeSet([
      Change(r.start, r.end, insert, endings: [ending, if (between) ending]),
    ], doc.length),
    selection: CodeSelection.caret(caret),
    event: EditEvent.newline,
    scrollIntoView: true,
  );
}

/// The ending a break inserted into [line] takes (A.5): the line's own,
/// or the document's dominant ending on the last line.
LineEnding splitEnding(CodeDocument doc, int line) {
  final ending = doc.lineEnding(line);
  return ending == LineEnding.none ? doc.dominantEnding : ending;
}

const _closers = {'{': '}', '(': ')', '[': ']'};
