import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 3 of B.3.2: The fold hover tint (`theme.foldHover`) over the rows
/// of the range under a hovered chevron (a fill, never a stripe).
// Its body arrives at S3; the signature is frozen at S2.
final class FoldHoverPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {}
}
