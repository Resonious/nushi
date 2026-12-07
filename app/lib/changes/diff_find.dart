import 'dart:typed_data';

import 'package:diff_view/diff_view.dart';
import 'package:find/find.dart' show Haystack, Query, segmentCharge;
import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show FileChange;

/// A find's match in a diff: its side, its line (from 0), where in the line
/// and how long, in UTF-16 units.
typedef DiffHit = ({PaneSide side, int line, int start, int length});

/// A hit's name for the find's list.
String hitKey(DiffHit h) => '${h.side.index}:${h.line}:${h.start}';

/// A diff's lines as a [Haystack], in the order ⌘F goes through them, top
/// to bottom: the sides walked together, so what's between two unchanged
/// lines is in order. An unchanged line is a segment once, on its new
/// side: its old side's same text is marked (each line in sight marks its
/// own) but not counted, so it isn't found twice.
class DiffHaystack implements Haystack {
  /// The lines [lineAt] reads, [oldLines] and [newLines] of them, walked
  /// once.
  new(this.lineAt, int oldLines, int newLines)
    : _at = _walk(lineAt, oldLines, newLines);

  /// A line of a side, plain (not as a find drew it: a large diff's
  /// earlier query would draw thousands).
  final DiffLine? Function(PaneSide side, int line) lineAt;

  // Each segment's side and line, as `line << 1 | side.index`.
  final List<int> _at;

  static List<int> _walk(
    DiffLine? Function(PaneSide side, int line) lineAt,
    int oldLines,
    int newLines,
  ) {
    final at = <int>[];
    void add(PaneSide side, int line) => at.add(line << 1 | side.index);
    var (o, n) = (0, 0);
    while (o < oldLines || n < newLines) {
      final old = o < oldLines ? lineAt(PaneSide.old, o) : null;
      final neu = n < newLines ? lineAt(PaneSide.neu, n) : null;
      if (old != null && old.kind != LineKind.unchanged) {
        add(PaneSide.old, o++);
      } else if (neu != null && neu.kind != LineKind.unchanged) {
        add(PaneSide.neu, n++);
      } else {
        if (neu != null) add(PaneSide.neu, n);
        o++;
        n++;
      }
    }
    return at;
  }

  /// Segment [segment]'s side.
  PaneSide sideOf(int segment) => PaneSide.values[_at[segment] & 1];

  /// Segment [segment]'s line (from 0) on its side.
  int lineOf(int segment) => _at[segment] >> 1;

  /// The segment of [side]'s line [line] (from 0), or -1 if it isn't one
  /// (an unchanged line's old side).
  int segmentOf(PaneSide side, int line) => _at.indexOf(line << 1 | side.index);

  /// The hit from [start] to [end] in segment [segment].
  DiffHit hit(int segment, int start, int end) => (
    side: sideOf(segment),
    line: lineOf(segment),
    start: start,
    length: end - start,
  );

  @override
  int get length => _at.length;

  @override
  String textOf(int segment) =>
      lineAt(sideOf(segment), lineOf(segment))?.text ?? '';

  @override
  int costOf(int segment) => segmentCharge;
}

/// Whether a changed file has [q] in its path or its text, either side.
bool fileHas(FileChange f, Query q) =>
    q.hitsIn(f.path).isNotEmpty ||
    q.hitsIn(f.newText).isNotEmpty ||
    q.hitsIn(f.oldText).isNotEmpty;

/// [line] with the [hits] on it drawn: tinted as a changed word is, and in
/// the capture [mark] (the current one, [now], in [markNow]) in place of
/// its syntax.
DiffLine markHits(
  DiffLine line,
  List<DiffHit> hits,
  DiffHit? now, {
  required int mark,
  required int markNow,
}) {
  final length = line.text.length;
  final captures = Int32List(length)..fillRange(0, length, -1);
  final syntax = line.syntax;
  for (var i = 0; i + 2 < syntax.length; i += 3) {
    final end = (syntax[i] + syntax[i + 1]).clamp(0, length);
    if (syntax[i] < end) captures.fillRange(syntax[i], end, syntax[i + 2]);
  }
  for (final h in hits) {
    captures.fillRange(
      h.start,
      (h.start + h.length).clamp(0, length),
      h == now ? markNow : mark,
    );
  }
  final runs = <int>[];
  for (var i = 0; i < length;) {
    var end = i + 1;
    while (end < length && captures[end] == captures[i]) {
      end++;
    }
    if (captures[i] >= 0) runs.addAll([i, end - i, captures[i]]);
    i = end;
  }
  return DiffLine(
    line: line.line,
    text: line.text,
    kind: line.kind,
    block: line.block,
    ending: line.ending,
    inner: Uint32List.fromList([
      ...line.inner,
      for (final h in hits) ...[h.start, h.length, innerChanged],
    ]),
    syntax: Uint32List.fromList(runs),
  );
}
