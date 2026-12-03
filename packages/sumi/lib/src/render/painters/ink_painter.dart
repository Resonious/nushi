import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 8 of B.3.2: Ink paragraphs (B.3.3): per fill colour present on a
/// row, the canvas clipped to the union of that fill's boxes, then that
/// fill's ink paragraph.
// Lane (d) fills the body; the signature is frozen at S2.
final class InkPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {}
}
