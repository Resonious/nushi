import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 2 of B.3.2: The current-line band (`theme.currentLine`, none when
/// null) over the caret line's rows.
// Lane (c) fills the body; the signature is frozen at S2.
final class CurrentLinePainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {}
}
