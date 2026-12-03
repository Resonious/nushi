import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 10 of B.3.2: The composing underline under the composing range,
/// thicker under the input method's selected clause.
// Its body arrives at S4; the signature is frozen at S2.
final class ComposingPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {}
}
