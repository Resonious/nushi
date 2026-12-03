import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 6 of B.3.2: Indent guides, 1 px at `ceil(x) + 0.5`, down a line's
/// first row only, from the model's indent columns (B-PAINT-8).
// Lane (d) fills the body; the signature is frozen at S2.
final class GuidePainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {}
}
