import 'dart:ui';

import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/painters/selection_painter.dart';

/// Layer 10 of B.3.2: the composing underline (FX21) under the input
/// method's marked text, `composingWidth` thick at the bottom of each of
/// its rows, in `theme.composing` or else the text's ink. Flutter's text
/// input reports no clauses, so `composingClauseWidth` has no clause to
/// mark yet.
final class ComposingPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    final composing = context.model.state.composing;
    if (composing == null || composing.isEmpty || rows.isEmpty) return;
    final theme = context.theme;
    final paint = Paint()
      ..color = theme.composing ?? theme.text.color ?? const Color(0xFF000000);
    final width = theme.composingWidth;
    for (final r in selectionRects(
      rows,
      context,
      composing.start,
      composing.end,
    )) {
      canvas.drawRect(
        Rect.fromLTRB(r.left, r.bottom - width, r.right, r.bottom),
        paint,
      );
    }
  }
}
