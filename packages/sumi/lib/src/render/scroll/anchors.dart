import 'package:flutter/rendering.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/scroll/chunks.dart';
import 'package:sumi/src/render/scroll/row_walk.dart';
import 'package:sumi/src/state/selection.dart';

// The anchors a layout takes when it carries none from the last one
// (B.5.1, B.5.3): the top row at the offset's pixels, and the least
// scroll that brings the caret's row into view.

/// An anchor at [column] of [line] whose row lands [dy] down the box.
ScrollAnchor anchorAt(
  LayoutInputs inputs,
  int line,
  int column, {
  required double dy,
}) {
  final doc = inputs.model.doc;
  final l = line.clamp(0, doc.lineCount - 1);
  final c = column.clamp(0, doc.lineLength(l));
  return ScrollAnchor(line: l, offset: doc.lineStart(l) + c, dy: dy);
}

/// The top row at the vertical offset's pixels: the row holding the
/// text area's top edge (`padding.top`), as the first row of its line,
/// or of its chunk in a wrapped long line, at that row's y.
ScrollAnchor freshAnchor(LayoutInputs inputs) {
  final g = inputs.geometry;
  final index = inputs.model.rows;
  if (index.totalRows == 0) {
    return ScrollAnchor(line: 0, offset: 0, dy: g.padding.top);
  }
  final row = (g.scrollY / g.lineHeight).floor().clamp(0, index.totalRows - 1);
  final (:cursor, :rowInLine) = index.cursorAtRow(row);
  final line = cursor.line;
  final long = cursor.longLine;
  var column = 0;
  var first = row - rowInLine;
  var chunk = 0;
  if (long != null && inputs.wrap) {
    final at = long.chunkAtRow(rowInLine);
    chunk = at.chunk;
    column = chunkStarts(inputs.model.doc, line)[chunk];
    first = row - at.rowInChunk;
  }
  final anchor = ScrollAnchor(
    line: line,
    offset: inputs.model.doc.lineStart(line) + column,
    dy: g.rowTop(first),
    chunk: chunk,
  );
  anchorCursors[anchor] = cursor;
  return anchor;
}

/// The least scroll that brings the caret at [column] of [line] inside
/// the viewport with a row to spare on each side (B.5.3); null when it is
/// inside already or hidden.
ScrollAnchor? caretAnchor(LayoutInputs inputs, int line, int column) {
  final g = inputs.geometry;
  final lh = g.lineHeight;
  final cursor = inputs.model.rows.cursorAtLine(line);
  if (cursor.displayRows == 0) return null;
  var rowInLine = 0;
  if (inputs.wrap) {
    final long = cursor.longLine;
    var chunk = 0;
    if (long != null) {
      chunk = chunkAt(chunkStarts(inputs.model.doc, line), column);
      rowInLine = long.rowOfChunk(chunk);
    }
    final layout = inputs.measurer.layout(
      line,
      chunk: chunk,
      width: inputs.wrapWidth,
    );
    final rect = layout.caretRect(
      column.clamp(layout.start, layout.start + layout.length),
      CaretBias.downstream,
    );
    rowInLine += (rect.top / lh).round();
  }
  final y = g.rowTop(cursor.row + rowInLine);
  final low = lh;
  final high = g.size.height - 2 * lh < low ? low : g.size.height - 2 * lh;
  final double dy;
  if (y < low) {
    dy = low;
  } else if (y > high) {
    dy = high;
  } else {
    return null;
  }
  final anchor = anchorAt(inputs, line, column, dy: dy);
  anchorCursors[anchor] = cursor;
  return anchor;
}

/// The caret's box in the box's coordinates when its line is laid out in
/// [rows], else null.
Rect? caretInRows(
  RowsInView rows,
  FrameGeometry geometry,
  int line,
  int column,
) {
  for (final p in rows.pieces) {
    if (p.line != line) continue;
    final end = p.layout.start + p.layout.length;
    if (column > end) continue;
    final rect = p.layout.caretRect(
      column.clamp(p.layout.start, end),
      CaretBias.downstream,
    );
    return rect.translate(geometry.textLeft + p.left, p.top);
  }
  return null;
}
