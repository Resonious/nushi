import 'dart:math' as math;
import 'dart:ui';

import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/text/document.dart';

// Where a laid-out piece sits in the box and which of its columns can be
// seen: what every painter of lane (d) asks before it draws a piece.

/// Box coordinates of [piece]'s top left: its x from the scrolled text
/// start, its y from the row walk.
Offset pieceOrigin(RowInView piece, FrameGeometry g) =>
    Offset(g.textLeft + piece.left, piece.top);

/// The whole-line columns of [piece] a painter asks about: all of them,
/// except on an unwrapped long line, where only those under the text area
/// (one cluster of slack each side, B-API-6); null when none of the piece
/// is in sight.
({int from, int to})? columnsInSight(
  RowInView piece,
  FrameGeometry g,
  CodeDocument doc, {
  required bool wrap,
}) {
  final layout = piece.layout;
  final start = layout.start;
  final end = start + layout.length;
  if (wrap || !doc.isLongLine(piece.line)) return (from: start, to: end);
  final left = pieceOrigin(piece, g).dx;
  final lo = g.textArea.left - left;
  final hi = g.textArea.right - left;
  if (hi < 0 || lo > layout.widthPx) return null;
  final from = layout.offsetAt(Offset(math.max(0, lo), 0)).column;
  final to = layout.offsetAt(Offset(math.min(layout.widthPx, hi), 0)).column;
  return (from: math.max(start, from - 1), to: math.min(end, to + 1));
}

/// [piece]'s model text: the line, or the long line's chunk.
String pieceText(CodeDocument doc, RowInView piece) =>
    doc.isLongLine(piece.line)
    ? doc.lineChunks(piece.line)[piece.chunk]
    : doc.lineText(piece.line);

/// The box rects of whole-line columns [from] to [to] of [piece], one per
/// row they cover.
List<Rect> boxesIn(RowInView piece, FrameGeometry g, int from, int to) {
  final origin = pieceOrigin(piece, g);
  return [for (final r in piece.layout.boxesFor(from, to)) r.shift(origin)];
}
