import 'dart:ui';

import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/paint/frame_fills.dart';
import 'package:sumi/src/widget/host.dart';

/// Layer 4 of B.3.2: Mark fills from the host's `MarkSource`s, asked for
/// rows in view only: custom, then `hit`, then `current` with its 1 px
/// `currentEdge`; boxes inflated by `markInflate`, corners `markRadius`.
/// A mark's boxes on one row from two chunks that share it (B.2.4) are
/// drawn as one.
final class MarkPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    final marks = marksInView(rows, context);
    if (marks.isEmpty) return;
    final theme = context.theme;
    for (final role in markOrder) {
      final boxes = <(CodeMark, RRect)>[];
      for (final onPiece in marks) {
        for (final m in onPiece) {
          if (m.mark.role != role) continue;
          for (final box in m.boxes) {
            final (mark, last) = boxes.isEmpty ? (null, null) : boxes.last;
            if (mark == m.mark &&
                last != null &&
                last.top == box.top &&
                last.right >= box.left) {
              final both = last.outerRect.expandToInclude(box.outerRect);
              boxes.last = (
                mark!,
                RRect.fromRectAndRadius(both, last.tlRadius),
              );
            } else {
              boxes.add((m.mark, box));
            }
          }
        }
      }
      for (final (mark, box) in boxes) {
        final fill = markFill(mark, theme);
        final edge = switch (role) {
          MarkRole.current => theme.currentEdge,
          MarkRole.custom => mark.edge,
          MarkRole.hit => null,
        };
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
