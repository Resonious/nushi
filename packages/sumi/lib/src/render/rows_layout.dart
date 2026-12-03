import 'dart:math' as math;

import 'package:sumi/src/render/frame.dart';

// The vertical model's half of RenderCodeText.performLayout (B.2, B.5.1):
// which line anchors the frame, which lines are laid out, how far the
// offset moves to keep the anchor still, and the extents. The box calls
// these in a fixed order and never decides any of it itself.
// Lane (b) fills the bodies; the signatures are frozen at S2. The stubs
// keep the top row still and lay out from the top row down.

/// The anchor of this layout (B.5.1): a pending jump or reveal first, then
/// the caret's row when it is in view and the view is focused, else the
/// top row.
ScrollAnchor takeAnchor(LayoutInputs inputs) {
  final pending = inputs.place.takePending(inputs);
  if (pending != null) return pending;
  final g = inputs.geometry;
  final index = inputs.model.rows;
  if (index.totalRows == 0) {
    return const ScrollAnchor(line: 0, offset: 0, dy: 0);
  }
  final row = ((g.scrollY - g.padding.top) / g.lineHeight).floor().clamp(
    0,
    index.totalRows - 1,
  );
  final at = index.lineAtRow(row);
  return ScrollAnchor(
    line: at.line,
    offset: inputs.model.doc.lineStart(at.line),
    dy: g.rowTop(row),
    rowInChunk: at.rowInLine,
  );
}

/// Lays out lines (or chunks) from [anchor]'s neighbourhood until
/// `geometry.rowBudget` rows are covered, writing each measured line's
/// rows to the row index, and returns them with their tops at the
/// index's rows after those writes.
RowsInView layOutRows(LayoutInputs inputs, ScrollAnchor anchor) {
  final g = inputs.geometry;
  final model = inputs.model;
  final index = model.rows;
  if (index.totalRows == 0) return RowsInView.empty;
  final top = ((g.scrollY - g.padding.top) / g.lineHeight).floor();
  final first = (top - 10).clamp(0, index.totalRows - 1);
  final laid = <({int line, List<RowInView> pieces})>[];
  var covered = 0;
  var line = index.lineAtRow(first).line;
  final budget = g.rowBudget;
  while (covered < budget && line < model.doc.lineCount) {
    if (index.displayRows(line) == 0) {
      line++;
      continue;
    }
    final long = model.doc.isLongLine(line) ? index.longLine(line) : null;
    final pieces = <RowInView>[];
    var rows = 0;
    var width = 0.0;
    if (long == null) {
      final layout = inputs.measurer.layout(line, width: inputs.wrapWidth);
      pieces.add(RowInView(layout: layout, row: 0, top: 0));
      rows = layout.rows;
      width = layout.widthPx;
    } else if (inputs.wrap) {
      // A long line's chunks stack; only those meeting the window are
      // laid out (B.2.6).
      final lineRow = index.rowOfLine(line);
      var c = first > lineRow
          ? long.chunkAtRow(math.min(first - lineRow, long.rows - 1)).chunk
          : 0;
      for (; c < long.chunkCount && covered + rows < budget; c++) {
        final layout = inputs.measurer.layout(
          line,
          chunk: c,
          width: inputs.wrapWidth,
        );
        pieces.add(RowInView(layout: layout, row: long.rowOfChunk(c), top: 0));
        rows += layout.rows;
      }
    } else {
      // Unwrapped, chunks sit side by side; those from the left edge of
      // the line to the viewport's right edge are laid out (B.2.6).
      final right = g.scrollX + g.textWidth;
      for (var c = 0; c < long.chunkCount && width <= right; c++) {
        final layout = inputs.measurer.layout(line, chunk: c);
        pieces.add(RowInView(layout: layout, row: 0, top: 0, left: width));
        width += layout.widthPx;
      }
      rows = 1;
    }
    if (long == null &&
        (!index.isMeasured(line) || index.ownRows(line) != rows)) {
      index.setMeasured(line, rows, widthPx: inputs.wrap ? null : width);
    }
    laid.add((line: line, pieces: pieces));
    covered += rows;
    line++;
  }
  return RowsInView([
    for (final l in laid)
      for (final p in l.pieces)
        RowInView(
          layout: p.layout,
          row: index.rowOfLine(l.line) + p.row,
          top: g.rowTop(index.rowOfLine(l.line) + p.row),
          left: p.left,
        ),
  ]);
}

/// How far each offset moves so [anchor] keeps its screen place after
/// [rows] were measured: 0 when it held. The box calls `correctBy` with a
/// non-zero value and lays out once more, at most two cycles a frame.
({double vertical, double horizontal}) anchorCorrection(
  LayoutInputs inputs,
  ScrollAnchor anchor,
  RowsInView rows,
) => (vertical: 0, horizontal: 0);

/// The largest scroll offsets (B.5.1): vertically `totalRows × lh +
/// padding.vertical + pastEnd` less the viewport, horizontally the widest
/// line less the text width (0 while wrapping).
({double maxY, double maxX}) scrollExtents(LayoutInputs inputs) {
  final g = inputs.geometry;
  final lh = g.lineHeight;
  final pastEnd = inputs.scrollPastEnd
      ? math.max(0, g.size.height - lh - g.padding.top)
      : 0.0;
  final height =
      inputs.model.rows.totalRows * lh + g.padding.vertical + pastEnd;
  final width = inputs.wrap ? 0.0 : inputs.model.rows.maxLinePx;
  return (
    maxY: math.max(0, height - g.size.height),
    maxX: math.max(0, width - g.textWidth),
  );
}
