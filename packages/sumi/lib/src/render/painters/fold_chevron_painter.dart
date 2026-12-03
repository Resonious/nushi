import 'dart:ui';

import 'package:sumi/src/render/frame.dart';

/// The fold column of layer 12 of B.3.2 (B.8.2): for each line in view
/// whose `chevronAt` is not `Chevron.none`, its chevron as two 1.5 px
/// strokes (never a glyph) centred in its `chevronBox`: `›` in
/// `theme.foldChevronFolded`, `⌄` in `theme.foldChevron`. The gutter
/// painter calls it last, inside the gutter's clip. It asks the fold
/// state and ranges once a line in view, never once a hidden line.
// Its body arrives with S3's fold view lane; the signature is frozen at
// S3's freeze.
final class FoldChevronPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {}
}
