import 'dart:ui';

import 'package:sumi/src/render/fold_geometry.dart';
import 'package:sumi/src/render/frame.dart';

// Hit tests of the fold view (B.8.2, B.9.5): which chevron or chip a
// point in the box is over, from the same boxes the painters draw
// (fold_geometry.dart). Gestures ask through `RenderCodeText`'s
// `foldChevronAt` and `foldChipAt`.

/// The header whose chevron press box ([chevronPressBox]) holds [local] (box
/// coordinates) in [rows], or null. A box counts only when the line heads
/// a range or a folded block (a chevron that shows on hover counts while
/// hidden, so the first press over the column folds). O(pieces in view
/// + log Rf).
int? hitChevron(RowsInView rows, PaintContext context, Offset local) {
  final g = context.geometry;
  if (!g.gutter.fold.contains(Offset(local.dx, g.gutter.fold.top))) {
    return null;
  }
  final lh = g.lineHeight;
  final pieces = rows.pieces;
  for (var i = 0; i < pieces.length; i++) {
    final p = pieces[i];
    if (local.dy < p.top) return null;
    if (local.dy >= p.top + lh) continue;
    // A line's first row only: a later chunk sharing the row is skipped.
    if (!holdsChevron(pieces, i, wrap: context.wrap)) continue;
    if (!chevronPressBox(g.gutter, p.top, lh).contains(local)) return null;
    return headsFold(context.model, p.line) ? p.line : null;
  }
  return null;
}

/// The folded header whose chip ([chipBox]) holds [local] in [rows], or
/// null. O(pieces in view + log F).
int? hitChip(RowsInView rows, PaintContext context, Offset local) {
  if (local.dx < context.geometry.gutter.right) return null;
  for (final p in rows.pieces) {
    final box = chipBox(p, context);
    if (box != null && box.contains(local)) return p.line;
  }
  return null;
}

/// The hover the pointer at [local] gives (B.8.2): over the gutter when
/// `local.dx` is left of `context.geometry.gutter.right`, over the
/// chevron [hitChevron] finds there. [FoldHover.none] for a pointer that
/// left the box.
FoldHover hoverAt(RowsInView rows, PaintContext context, Offset? local) {
  if (local == null) return FoldHover.none;
  final size = context.geometry.size;
  if (local.dx < 0 ||
      local.dy < 0 ||
      local.dx >= size.width ||
      local.dy >= size.height ||
      local.dx >= context.geometry.gutter.right) {
    return FoldHover.none;
  }
  return FoldHover(overGutter: true, chevron: hitChevron(rows, context, local));
}
