import 'package:flutter/foundation.dart' show listEquals;
import 'package:markdown/markdown.dart' as md;
import 'package:markdown_view/src/copy/escape.dart';
import 'package:markdown_view/src/copy/slot_text.dart';
import 'package:markdown_view/src/copy/slots.dart';
import 'package:markdown_view/src/fence.dart';
import 'package:markdown_view/src/heal.dart';
import 'package:markdown_view/src/streaming_markdown.dart';
import 'package:markdown_view/src/tags.dart';

part 'write_blocks.dart';
part 'write_code_tables.dart';
part 'write_inline.dart';

// A selection in one body written back as Markdown, from the parse the
// body was drawn from. One rule decides every construct's markers: after
// the selection's whitespace is set aside, a construct is written with
// its markers only when the selection reaches outside its text or takes
// its glyph (a bullet, a number, a box); a selection wholly inside one
// copies just its characters.

/// The Markdown of [body]'s [SlotText.text] from [start] to [end].
///
/// Whitespace of the text at either end is set aside before the rule is
/// applied and put back outside what is written. A widget that stands
/// for one thing (a file link's pieces, a chip, a footnote's number) is
/// taken whole when any of it is. [chip] says which links were drawn as
/// chips: one selected alone copies its address.
String markdownOf(
  SlotText body,
  int start,
  int end, {
  bool Function(md.Element link)? chip,
}) {
  final text = body.text;
  var s = start;
  var e = end;
  bool trims(int i) {
    if (!_isSpace(text.codeUnitAt(i))) return false;
    final at = body.slotAt(i);
    return at != null && body.slots[at.$1] is RunSlot;
  }

  while (s < e && trims(s)) {
    s++;
  }
  while (e > s && trims(e - 1)) {
    e--;
  }
  final lead = text.substring(start, s);
  final trail = text.substring(e, end);
  if (s >= e) return '$lead$trail';
  final isChip = chip ?? (_) => false;
  for (final (element, segment) in body.atomSegments) {
    final whole = segment is! ChipSegment || isChip(element);
    final x = body.extentOf(element);
    if (!whole || x == null) continue;
    if (x.start < s && s < x.end) s = x.start;
    if (x.start < e && e < x.end) e = x.end;
  }
  final w = _Writer(body, s, e, isChip);
  return '$lead${w.flow(body.nodes)}$trail';
}

/// [shown], text copied as it showed outside drawn Markdown (a tool's
/// header, a command, a body that didn't match its parse), as Markdown
/// that shows it again: escaped at the lowest level whose parse does
/// (`Edit app/__init__.py` would turn bold), else as it is. Its lines stay
/// lines: a hard break (`\` and a newline) between two, as a single
/// newline would join them; a blank line stays a gap.
String markdownOfShown(String shown) {
  for (var level = 1; level <= maxEscapeLevel; level++) {
    final written = _hardBreaks(escapeText(shown, level, lineStart: true));
    if (_showsLinesAs(written, shown)) return written;
  }
  return shown;
}

/// [text] with a hard break (`\`) at the end of each line that another
/// line follows; a blank line, before or after, is a gap and gets none.
String _hardBreaks(String text) {
  final lines = text.split('\n');
  return [
    for (final (i, line) in lines.indexed)
      if (i + 1 < lines.length &&
          line.trim().isNotEmpty &&
          lines[i + 1].trim().isNotEmpty)
        '$line\\'
      else
        line,
  ].join('\n');
}

/// [_showsAs], each line apart: [written], parsed, shows [shown]'s lines.
bool _showsLinesAs(String written, String shown) {
  List<String> lines(String s) => [
    for (final l in s.split('\n'))
      if (_squeezed(l) case final q when q.isNotEmpty) q,
  ];
  final again = SlotText.of(written, const MarkdownConfig()).text;
  return listEquals(lines(again), lines(shown));
}

/// The words [markdown] shows, on one line: a bullet as `•`, a code
/// block as its code, an image as `[image: its alt]`, another widget as
/// nothing; for a preview cut to a few lines.
String markdownWords(String markdown, {bool lineBreaks = false}) {
  final body = SlotText.of(markdown, MarkdownConfig(lineBreaks: lineBreaks));
  final images = <(Extent, String)>[];
  void visit(md.Node n) {
    if (n is! md.Element) return;
    final x = body.extentOf(n);
    if ((n.tag == 'img' || n.tag == htmlImageTag) && x != null) {
      final alt = n.attributes['alt'] ?? '';
      final src = n.attributes['src'] ?? '';
      images.add((x, '[image: ${alt.isEmpty ? src : alt}]'));
    }
    n.children?.forEach(visit);
  }

  body.nodes.forEach(visit);
  var text = body.text;
  for (final (x, words) in images.reversed) {
    text = text.replaceRange(x.start, x.end, ' $words ');
  }
  return _squeezed(text);
}

bool _isSpace(int c) => c == 0x20 || c == 0x09 || c == 0x0A;

/// One selection's writing.
class _Writer {
  new(this.body, this.start, this.end, this.isChip);

  final SlotText body;

  /// The selection, trimmed and taking widgets whole.
  final int start;
  final int end;

  final bool Function(md.Element link) isChip;

  /// The list items written with their markers.
  late final Set<md.Element> markedItems = findMarkedItems();

  /// Whether the selection takes any of [x].
  bool touches(Extent? x) => x != null && _within(x, (start, end));

  /// Whether the selection is wholly inside [x].
  bool inside(Extent? x) => x != null && start >= x.start && end <= x.end;
}

/// Whether [range] takes any of [x]; an empty [x] when the range crosses
/// it.
bool _within(Extent x, (int, int) range) {
  final (a, b) = range;
  return x.start == x.end
      ? a <= x.start && x.end <= b && a < b
      : a < x.end && b > x.start;
}
