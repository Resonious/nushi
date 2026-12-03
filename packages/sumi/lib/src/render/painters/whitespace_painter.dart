import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 9 of B.3.2: Whitespace marks when on, and special marks always
/// (B.2.5, B-PAINT-8): a dot per space, an arrow per tab, an outlined
/// square per U+3000, an open circle per U+00A0, a filled box per control,
/// separator or bidi character, a bar per zero-width one.
// Lane (d) fills the body; the signature is frozen at S2.
final class WhitespacePainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {}
}
