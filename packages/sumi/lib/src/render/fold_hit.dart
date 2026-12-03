import 'dart:ui';

import 'package:sumi/src/render/fold_geometry.dart';
import 'package:sumi/src/render/frame.dart';

// Hit tests of the fold view (B.8.2, B.9.5): which chevron or chip a
// point in the box is over, from the same boxes the painters draw
// (fold_geometry.dart). Gestures ask through `RenderCodeText`'s
// `foldChevronAt` and `foldChipAt`. Signatures frozen at S3's freeze;
// the S3 fold view lane fills the bodies.

/// The header whose chevron box ([chevronBox]) holds [local] (box
/// coordinates) in [rows], or null. A box counts only when the line heads
/// a range or a folded block (a chevron that shows on hover counts while
/// hidden, so the first press over the column folds). O(pieces in view
/// + log Rf).
int? hitChevron(RowsInView rows, PaintContext context, Offset local) => null;

/// The folded header whose chip ([chipBox]) holds [local] in [rows], or
/// null. O(pieces in view + log F).
int? hitChip(RowsInView rows, PaintContext context, Offset local) => null;

/// The hover the pointer at [local] gives (B.8.2): over the gutter when
/// `local.dx` is left of `context.geometry.gutter.right`, over the
/// chevron [hitChevron] finds there. [FoldHover.none] for a pointer that
/// left the box.
FoldHover hoverAt(RowsInView rows, PaintContext context, Offset? local) =>
    FoldHover.none;
