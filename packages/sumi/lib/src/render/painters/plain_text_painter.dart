import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 7 of B.3.2: The plain paragraphs of the rows in view.
// Lane (a) fills the body; the signature is frozen at S2.
final class PlainTextPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {}
}
