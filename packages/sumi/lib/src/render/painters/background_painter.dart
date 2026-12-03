import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 1 of B.3.2: `theme.background` over the whole box.
final class BackgroundPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    canvas.drawRect(
      Offset.zero & context.geometry.size,
      Paint()..color = context.theme.background,
    );
  }
}
