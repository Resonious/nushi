import 'dart:ui';

import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/paint/frame_fills.dart';
import 'package:sumi/src/render/paint/pieces.dart';

/// Layer 8 of B.3.2: Ink paragraphs (B.3.3): per fill colour present on a
/// row, the canvas clipped to the union of that fill's boxes, then that
/// fill's ink paragraph.
final class InkPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    final marks = marksInView(rows, context);
    final g = context.geometry;
    for (final (i, piece) in rows.pieces.indexed) {
      final fills = fillsOn(
        piece,
        marks.isEmpty ? const [] : marks[i],
        context,
      );
      if (fills.isEmpty) continue;
      final origin = pieceOrigin(piece, g);
      for (final f in fills) {
        canvas
          ..save()
          ..clipPath(f.area);
        piece.layout.paintInk(canvas, origin, f.fill);
        canvas.restore();
      }
    }
  }
}
