import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 12 of B.3.2: The gutter: its background, the `before` columns,
/// line numbers (from digit paragraphs built once per theme and scaler,
/// B.2.7), the `after` columns and the fold column (empty at S2).
// Lane (d) fills the body; the signature is frozen at S2.
final class GutterPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {}
}
