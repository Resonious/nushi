import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 5 of B.3.2: The selection fill (`selection`, or
/// `selectionUnfocused` without focus): boxes one row high, a selected
/// break reaching the text area's right edge (B.6.1).
// Lane (c) fills the body; the signature is frozen at S2.
final class SelectionPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {}
}
