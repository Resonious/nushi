import 'dart:ui';

import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/paint/indent_levels.dart';
import 'package:sumi/src/render/paint/pieces.dart';

/// Layer 6 of B.3.2: Indent guides, 1 px at `ceil(x) + 0.5`, down a line's
/// first row only, from the model's indent columns (B-PAINT-8).
final class GuidePainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    if (!context.indentGuides || rows.isEmpty) return;
    final levels = IndentLevels(context.model);
    final g = context.geometry;
    final step = levels.unit * context.metrics.narrowAdvance;
    final paint = Paint()
      ..color = context.theme.indentGuide
      ..strokeWidth = 1;
    for (final piece in rows.pieces) {
      if (piece.chunk != 0) continue;
      final level = levels.of(piece.line);
      final origin = pieceOrigin(piece, g);
      for (var k = 0; k < level; k++) {
        final x = (origin.dx + k * step).ceilToDouble() + 0.5;
        canvas.drawLine(
          Offset(x, origin.dy),
          Offset(x, origin.dy + g.lineHeight),
          paint,
        );
      }
    }
  }
}
