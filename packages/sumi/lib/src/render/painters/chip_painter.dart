import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 11 of B.3.2: Fold chips: a filled pill holding `…` after a folded
/// header's last glyph (B.8.2).
// Its body arrives at S3; the signature is frozen at S2.
final class ChipPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {}
}
