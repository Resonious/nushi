import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 7 of B.3.2: The plain paragraphs of the rows in view, each at
/// its piece's place, scrolled sideways with the text; pieces wholly
/// above or below the box are skipped.
final class PlainTextPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    final g = context.geometry;
    for (final piece in rows.pieces) {
      final bottom = piece.top + piece.rows * g.lineHeight;
      if (bottom <= 0 || piece.top >= g.size.height) continue;
      piece.layout.paint(canvas, Offset(g.textLeft + piece.left, piece.top));
    }
  }
}
