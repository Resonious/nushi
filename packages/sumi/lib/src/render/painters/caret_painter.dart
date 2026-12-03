import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 13 of B.3.2: The caret (`theme.caret`, `caretWidth` wide, one row
/// high) when focused and in its blink-on half. Drawn after the content
/// picture on every paint, so a blink records nothing else (B-PAINT-3).
// Lane (c) fills the body; the signature is frozen at S2.
final class CaretPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {}
}
