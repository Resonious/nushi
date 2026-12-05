import 'dart:ui';

import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/painters/selection_painter.dart';
import 'package:sumi/src/widget/theme.dart';

/// Layer 10 of B.3.2: the composing underline (FX21) under the input
/// method's marked text, `CodeTextTheme.composingWidth` thick at the
/// bottom of each of its rows, in the text's ink. Flutter's text input
/// reports no clauses, so no clause is marked.
final class ComposingPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    final composing = context.model.state.composing;
    if (composing == null || composing.isEmpty || rows.isEmpty) return;
    final paint = Paint()
      ..color = context.theme.text.color ?? const Color(0xFF000000);
    const width = CodeTextTheme.composingWidth;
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
