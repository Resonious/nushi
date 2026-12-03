import 'dart:ui';

import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/state/selection.dart';

/// Layer 13 of B.3.2: The caret (`theme.caret`, `caretWidth` wide, one row
/// high) when focused and in its blink-on half. Drawn after the content
/// picture on every paint, so a blink records nothing else (B-PAINT-3).
final class CaretPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    if (!context.caretVisible) return;
    final rect = caretRectIn(rows, context);
    if (rect == null) return;
    canvas.drawRect(rect, Paint()..color = context.theme.caret);
  }
}

/// The caret's rect at the selection's head, in the box's coordinates;
/// null when its line is not laid out. At a long line's chunk edge the
/// later chunk takes it, unless the head's bias is upstream.
Rect? caretRectIn(RowsInView rows, PaintContext context) {
  final model = context.model;
  final head = model.selection.primary;
  final doc = model.doc;
  final line = doc.lineAt(head.head);
  final column = head.head - doc.lineStart(line);
  RowInView? at;
  for (final p in rows.pieces) {
    if (p.line != line) continue;
    final layout = p.layout;
    if (column < layout.start || column > layout.start + layout.length) {
      continue;
    }
    at = p;
    if (column < layout.start + layout.length) break;
    if (head.bias == CaretBias.upstream) break;
  }
  if (at == null) return null;
  final caret = at.layout.caretRect(column, head.bias);
  return caret.shift(Offset(context.geometry.textLeft + at.left, at.top));
}
