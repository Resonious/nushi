import 'package:markdown/markdown.dart' as md;
import 'package:markdown_view/src/copy/slots.dart';
import 'package:markdown_view/src/stream_marks.dart';
import 'package:markdown_view/src/streaming_markdown.dart';

// A body's slots laid end to end as one text, so a selection in a body is
// two offsets and every node of the parse a range of them. A copy as
// Markdown maps a selection's ends here and writes what lies between
// (`write.dart`).

/// Where a node of the parse shows in a [SlotText]: from `start` to `end`.
typedef Extent = ({int start, int end});

/// A body's parse and its slots, laid end to end: each slot's text, one
/// separator between two slots, one before the first and one after the
/// last, so a selection that reaches out of the body starts or ends on
/// one. A bullet, a number or a box is followed by a space, any other
/// slot by a newline. A run shows its text (a chip its link's text), a
/// code block its code as written, a rule `---`, any other atom one
/// [placeholder].
final class SlotText {
  new _(this.config, this.nodes, this.slots) {
    _lay();
    for (final n in nodes) {
      _extentOf(n, null);
    }
  }

  /// [data] parsed with [config] and laid out as text.
  factory of(String data, MarkdownConfig config) {
    final nodes = config.parse(data);
    return SlotText._(config, nodes, slotsIn(nodes, config));
  }

  /// What the body was parsed with.
  final MarkdownConfig config;

  /// The parse.
  final List<md.Node> nodes;

  /// The parse's slots, in order.
  final List<Slot> slots;

  /// The slots laid end to end.
  late final String text;

  /// Where each slot starts in [text].
  final List<int> starts = [];

  final _extents = Map<md.Node, Extent>.identity();
  final _glyphs = Map<md.Element, Extent>.identity();
  final _segments = Map<md.Node, (TextSegment, int)>.identity();
  final _atoms = Map<md.Element, Segment>.identity();
  final _parents = Map<md.Node, md.Element>.identity();
  final _code = Map<md.Element, String>.identity();

  /// The offset in [text] of [offset] in slot [slot].
  int at(int slot, int offset) => starts[slot] + offset;

  /// Where [node] shows, an item without its bullet or box; null when it
  /// shows nothing.
  Extent? extentOf(md.Node node) => _extents[node];

  /// Where list item [item]'s bullet, number or box shows.
  Extent? glyphOf(md.Element item) => _glyphs[item];

  /// The text segment [node] shows as and where it starts in [text].
  (TextSegment, int)? segmentOf(md.Node node) => _segments[node];

  /// The segment drawing [element] as a widget in a run (a file link's
  /// pieces, a heading's mark, the caret) or a link built by the link
  /// builder.
  Segment? atomSegmentOf(md.Element element) => _atoms[element];

  /// Every element drawn as a widget in a run, as a link built by the
  /// link builder, or as a footnote's number, with its segment.
  Iterable<(md.Element, Segment)> get atomSegments =>
      _atoms.entries.map((e) => (e.key, e.value));

  /// The element [node] is a child of; null at the top.
  md.Element? parentOf(md.Node node) => _parents[node];

  /// The code a code block (`pre`) shows, as written.
  String? codeOf(md.Element pre) => _code[pre];

  /// The slot at [offset] of [text], and the offset in it; null on a
  /// separator.
  (int, int)? slotAt(int offset) {
    var lo = 0;
    var hi = slots.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (starts[mid] > offset) {
        hi = mid - 1;
      } else {
        lo = mid + 1;
      }
    }
    if (hi < 0) return null;
    final local = offset - starts[hi];
    return local < _lengths[hi] ? (hi, local) : null;
  }

  final _lengths = <int>[];

  void _lay() {
    final out = StringBuffer('\n');
    for (final (i, s) in slots.indexed) {
      if (i > 0) {
        out.write(
          slots[i - 1] is BulletSlot || slots[i - 1] is BoxSlot ? ' ' : '\n',
        );
      }
      starts.add(out.length);
      final shown = switch (s) {
        AtomSlot(:final element) when element.tag == 'pre' =>
          _code[element] = codeIn(element),
        AtomSlot() => placeholder,
        RuleSlot() => '---',
        _ => s.shown,
      };
      _lengths.add(shown.length);
      out.write(shown);
      _place(s, starts.last);
    }
    out.write('\n');
    text = out.toString();
  }

  void _place(Slot s, int start) {
    final length = _lengths.last;
    switch (s) {
      case BulletSlot(:final item) || BoxSlot(:final item):
        _glyphs[item] = (start: start, end: start + length);
      case AtomSlot(:final element) || RuleSlot(:final element):
        _extents[element] = (start: start, end: start + length);
      case RunSlot(:final segments):
        var at = start;
        for (final seg in segments) {
          final e = (start: at, end: at + seg.shown.length);
          switch (seg) {
            case TextSegment(:final node):
              _extents[node] = e;
              _segments[node] = (seg, at);
              // A footnote's number stands for its label, whole.
              if (node is md.Element && node.tag == 'sup') _atoms[node] = seg;
            case AtomSegment(:final element) || ChipSegment(:final element):
              _extents[element] = e;
              _atoms[element] = seg;
          }
          at = e.end;
        }
    }
  }

  /// [node]'s extent: its own, joined with its children's and their
  /// items' glyphs.
  Extent? _extentOf(md.Node node, md.Element? parent) {
    if (parent != null) _parents[node] = parent;
    var e = _extents[node];
    if (node is md.Element) {
      for (final c in node.children ?? const <md.Node>[]) {
        e = join(e, _extentOf(c, node));
        if (c is md.Element) e = join(e, _glyphs[c]);
      }
    }
    if (e != null) _extents[node] = e;
    return e;
  }
}

/// [a] and [b] together.
Extent? join(Extent? a, Extent? b) {
  if (a == null) return b;
  if (b == null) return a;
  return (
    start: a.start < b.start ? a.start : b.start,
    end: a.end > b.end ? a.end : b.end,
  );
}

/// The code a code block (`pre`) shows, as its builder gets it: the
/// stream's marks out, its last line break gone (`code_block.dart`).
String codeIn(md.Element pre) {
  final code = unmarked(pre.textContent);
  return code.endsWith('\n') ? code.substring(0, code.length - 1) : code;
}
