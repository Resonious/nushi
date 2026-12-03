import 'dart:math' as math;
import 'dart:ui';

import 'package:sumi/src/render/fold_geometry.dart';
import 'package:sumi/src/render/frame.dart';

/// The fold column of layer 12 of B.3.2 (B.8.2): for each line in view
/// whose `chevronAt` is not `Chevron.none`, its chevron as two 1.5 px
/// strokes (never a glyph) centred in its `chevronBox`: `›` in
/// `theme.foldChevronFolded`, `⌄` in `theme.foldChevron`. The gutter
/// painter calls it last, inside the gutter's clip. It asks the fold
/// state and ranges once a line in view, never once a hidden line.
final class FoldChevronPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  /// The stroke width (B.8.2).
  static const double stroke = 1.5;

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    final g = context.geometry;
    final lh = g.lineHeight;
    final theme = context.theme;
    // Half the chevron's long side: it stays inside the column and the row.
    final s = math.min(g.gutter.fold.width, lh) * 0.25;
    final pieces = rows.pieces;
    for (var i = 0; i < pieces.length; i++) {
      final p = pieces[i];
      if (!holdsChevron(pieces, i, wrap: context.wrap)) continue;
      final kind = chevronAt(context.model, p.line, context.foldHover);
      if (kind == Chevron.none) continue;
      final c = chevronBox(g.gutter, p.top, lh).center;
      final folded = kind == Chevron.folded;
      // Both shapes are centred on the box's centre, so a press that
      // turns one into the other moves nothing (B.8.2).
      final path = folded
          ? (Path()
              ..moveTo(c.dx - s / 2, c.dy - s)
              ..lineTo(c.dx + s / 2, c.dy)
              ..lineTo(c.dx - s / 2, c.dy + s))
          : (Path()
              ..moveTo(c.dx - s, c.dy - s / 2)
              ..lineTo(c.dx, c.dy + s / 2)
              ..lineTo(c.dx + s, c.dy - s / 2));
      canvas.drawPath(
        path,
        Paint()
          ..color = folded ? theme.foldChevronFolded : theme.foldChevron
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }
}
