import 'dart:ui';

import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/paint/frame_fills.dart';
import 'package:sumi/src/widget/host.dart';

/// Layer 4 of B.3.2: Mark fills from the host's `MarkSource`s, asked for
/// rows in view only: custom, then `hit`, then `current` with its 1 px
/// `currentEdge`; boxes inflated by `markInflate`, corners `markRadius`.
final class MarkPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    final marks = marksInView(rows, context);
    if (marks.isEmpty) return;
    final theme = context.theme;
    for (final role in markOrder) {
      for (final onPiece in marks) {
        for (final m in onPiece) {
          if (m.mark.role != role) continue;
          final fill = markFill(m.mark, theme);
          final edge = switch (role) {
            MarkRole.current => theme.currentEdge,
            MarkRole.custom => m.mark.edge,
            MarkRole.hit => null,
          };
          for (final box in m.boxes) {
            if (fill != null) canvas.drawRRect(box, Paint()..color = fill);
            if (edge != null) {
              canvas.drawRRect(
                box.deflate(0.5),
                Paint()
                  ..color = edge
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 1,
              );
            }
          }
        }
      }
    }
  }
}
