import 'dart:math' as math;
import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 2 of B.3.2: The current-line band (`theme.currentLine`, none when
/// null) over the caret line's rows, the text area's whole width. It shows
/// with or without focus, as the line number's caret style does.
final class CurrentLinePainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    final color = context.theme.currentLine;
    if (color == null) return;
    final doc = context.model.doc;
    final line = doc.lineAt(context.model.selection.primary.head);
    final lh = context.geometry.lineHeight;
    double? top;
    double? bottom;
    for (final p in rows.pieces) {
      if (p.line != line) continue;
      final end = p.top + p.rows * lh;
      top = top == null ? p.top : math.min(top, p.top);
      bottom = bottom == null ? end : math.max(bottom, end);
    }
    if (top == null || bottom == null) return;
    final area = context.geometry.textArea;
    canvas.drawRect(
      Rect.fromLTRB(area.left, top, area.right, bottom),
      Paint()..color = color,
    );
  }
}
