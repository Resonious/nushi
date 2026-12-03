import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// Layer 4 of B.3.2: Mark fills from the host's `MarkSource`s, asked for
/// rows in view only: custom, then `hit`, then `current` with its 1 px
/// `currentEdge`; boxes inflated by `markInflate`, corners `markRadius`.
// Lane (d) fills the body; the signature is frozen at S2.
final class MarkPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {}
}
