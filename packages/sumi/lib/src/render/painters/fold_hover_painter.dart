import 'dart:math' as math;
import 'dart:ui';

import 'package:sumi/src/render/fold_geometry.dart';
import 'package:sumi/src/render/frame.dart';

/// Layer 3 of B.3.2: The fold hover tint (`theme.foldHover`) over the rows
/// of the range under a hovered chevron (a fill, never a stripe): the
/// header's rows to its last hidden line's, as many of them as are laid
/// out, across the whole text area.
final class FoldHoverPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    final header = context.foldHover.chevron;
    if (header == null || rows.isEmpty) return;
    final lines = hoverLines(context.model, header);
    if (lines == null) return;
    final g = context.geometry;
    final lh = g.lineHeight;
    double? top;
    var bottom = 0.0;
    for (final p in rows.pieces) {
      if (p.line < lines.first) continue;
      if (p.line > lines.last) break;
      top ??= p.top;
      bottom = math.max(bottom, p.top + p.rows * lh);
      // A folded header's chip row is one of its rows.
      final chip = chipBox(p, context);
      if (chip != null) bottom = math.max(bottom, chip.bottom + 2);
    }
    if (top == null) return;
    final area = g.textArea;
    canvas.drawRect(
      Rect.fromLTRB(area.left, top, area.right, bottom),
      Paint()..color = context.theme.foldHover,
    );
  }
}
