import 'dart:math' as math;

import 'package:sumi/src/render/fold_geometry.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/scroll/anchors.dart';
import 'package:sumi/src/render/scroll/row_walk.dart';

// The vertical model's half of RenderCodeText.performLayout (B.2, B.5.1):
// which line anchors the frame, which lines are laid out, how far the
// offset moves to keep the anchor still, and the extents. The box calls
// these in a fixed order and never decides any of it itself. The walk is
// `RowWalk`'s; the anchors the view keeps between layouts are
// `ViewPlace`'s.

/// What each layout's walk decided, for its correction.
final Expando<WalkResult> _walks = Expando('row walk');

/// The anchor of this layout (B.5.1): a pending jump, reveal or restore
/// first, then the anchor the last layout kept (the caret's row when it
/// was in view and the view focused, else the top row) moved by any
/// scroll since, else the top row at the offset's pixels.
ScrollAnchor takeAnchor(LayoutInputs inputs) =>
    inputs.place.takePending(inputs) ??
    inputs.place.carried(inputs) ??
    freshAnchor(inputs);

/// Lays out lines (or chunks) from [anchor]'s neighbourhood until the
/// viewport and `overscanRows` rows each side are covered, writing each
/// measured line's rows to the row index, and returns them with their
/// tops at the index's rows after those writes.
RowsInView layOutRows(LayoutInputs inputs, ScrollAnchor anchor) {
  if (inputs.model.rows.totalRows == 0) return RowsInView.empty;
  final walk = RowWalk(inputs);
  var x = inputs.wrap ? 0.0 : math.max(0.0, inputs.horizontal.pixels);
  if (!inputs.wrap) {
    final reveal = inputs.place.takeSideReveal();
    final side = reveal == null ? inputs.place.carriedSide(inputs) : null;
    if (reveal != null) {
      x = walk.revealSide(reveal.line, reveal.column, x);
    } else if (side != null &&
        side.line < inputs.model.doc.lineCount &&
        inputs.model.doc.isLongLine(side.line)) {
      x = walk.holdSide(side.line, side.chunk, side.dx);
    }
  }
  final (rows, result) = walk.run(anchor, x);
  _walks[rows] = result;
  return rows;
}

/// How far each offset moves so [anchor] keeps its screen place after
/// [rows] were measured: 0 when it held. The box calls `correctBy` with a
/// non-zero value and lays out once more, at most two cycles a frame. The
/// offsets land inside `[0, max]` (B.5.1), so no path asks for a negative
/// one.
({double vertical, double horizontal}) anchorCorrection(
  LayoutInputs inputs,
  ScrollAnchor anchor,
  RowsInView rows,
) {
  final g = inputs.geometry;
  final walk = _walks[rows];
  final extents = scrollExtents(inputs);
  final y = g.scrollY;
  final x = inputs.horizontal.pixels;
  final wantY = walk == null
      ? y
      : walk.anchorRow * g.lineHeight + g.padding.top - anchor.dy;
  final wantX = inputs.wrap ? 0.0 : (walk?.scrollX ?? x);
  final fix = (
    vertical: wantY.clamp(0, extents.maxY).toDouble() - y,
    horizontal: wantX.clamp(0, extents.maxX).toDouble() - x,
  );
  if (walk != null) {
    inputs.place.keep(
      inputs,
      anchor,
      walk,
      y: y + fix.vertical,
      x: x + fix.horizontal,
    );
  }
  return fix;
}

/// Brings each offset inside `[0, max]` of the extents as the index has
/// them now (B.5.1), so the anchor is taken where the frame can show it;
/// true when one moved. An anchor the last layout kept keeps its screen
/// place through the clamp, which is no scroll of the user's: rows that
/// went (Fold all above the end) leave the row under the pointer or the
/// caret where it was, and the correction lands the offset.
bool clampOffsets(LayoutInputs inputs) {
  final extents = scrollExtents(inputs);
  var moved = false;
  for (final (offset, max, vertical) in [
    (inputs.vertical, extents.maxY, true),
    if (!inputs.wrap) (inputs.horizontal, extents.maxX, false),
  ]) {
    final to = offset.pixels.clamp(0.0, max);
    if (to != offset.pixels) {
      final by = to - offset.pixels;
      offset.correctBy(by);
      inputs.place.clamped(by, vertical: vertical);
      moved = true;
    }
  }
  return moved;
}

/// The largest scroll offsets (B.5.1): vertically `totalRows × lh +
/// padding.top + below` less the viewport, where `below` is
/// `padding.bottom`, or with scroll past end the room that brings the last
/// row to `padding.top` when larger (the read-only source's rule,
/// `pastEndPadding`); horizontally the widest line with its end caret and
/// two columns, and while anything is folded room for a chip after it
/// (B.8.2), less the text width (0 while wrapping).
({double maxY, double maxX}) scrollExtents(LayoutInputs inputs) {
  final g = inputs.geometry;
  final lh = g.lineHeight;
  final below = inputs.scrollPastEnd
      ? math.max(g.padding.bottom, g.size.height - lh - g.padding.top)
      : g.padding.bottom;
  final height = inputs.model.rows.totalRows * lh + g.padding.top + below;
  // Unwrapped, the widest line's end caret shows with two columns to
  // spare, as a reveal leaves it (B.5.3).
  final chip = inputs.model.folds.isEmpty
      ? 0.0
      : chipGap + chipWidth(inputs.metrics);
  final width = inputs.wrap
      ? 0.0
      : inputs.model.rows.maxLinePx +
            math.max(g.caretWidth + 2 * inputs.metrics.narrowAdvance, chip);
  return (
    maxY: math.max(0, height - g.size.height),
    maxX: math.max(0, width - g.textWidth),
  );
}
