import 'dart:math' as math;
import 'dart:ui';

import 'package:sumi/src/layout/line_layout.dart';
import 'package:sumi/src/layout/line_measurer.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/widget/controller.dart';

/// One piece of a line as laid out: its layout, its first row within the
/// line and its x from the text's column 0.
typedef LinePiece = ({MeasuredLine layout, int row, double left});

/// A caret position and the side of a wrap edge it draws on.
typedef CaretAt = ({int offset, CaretBias bias});

/// The visual rows of the box's lines, for the moves and hits that think
/// in rows (B.6.2, B.9.3): which row a caret is on, its x, and what lies
/// at an x on a row. A piece in view comes from the last layout; one out
/// of view is laid out by a spare measurer, dropped by [dispose]. A long
/// line's chunks take their row in the line (wrapped) or their x
/// (unwrapped) from the row index, so only the chunk a question lands in
/// is laid out (B.2.6).
final class TextRows {
  /// The rows of [box], which has laid out at least once.
  new(this.box);

  /// The render box.
  final RenderCodeText box;

  LineMeasurer? _spare;

  CodeModel get _model => modelOf(box.controller);

  /// `lh`.
  double get lineHeight => box.geometry!.lineHeight;

  /// Piece [chunk] of [line] (0 for a line that is not long).
  LinePiece pieceOf(int line, int chunk) {
    final long = _model.rows.longLine(line);
    final row = long != null && box.wrap ? long.paragraphRow(chunk) : 0;
    for (final p in box.rowsInView.pieces) {
      if (p.line == line && p.chunk == chunk) {
        return (layout: p.layout, row: row, left: p.left);
      }
    }
    final left = long != null && !box.wrap ? long.chunkLeft(chunk) : 0.0;
    final spare = _spare ??=
        newLineMeasurer(_model, highlightsOf(box.controller))..configure(
          theme: box.theme,
          metrics: box.metrics!,
          tabSize: _model.tabSize,
        );
    final width = box.wrap ? box.geometry!.wrapWidth : null;
    final layout = spare.layout(line, chunk: chunk, width: width);
    return (layout: layout, row: row, left: left);
  }

  /// The rows [line] takes.
  int rowsOf(int line) {
    final long = _model.rows.longLine(line);
    if (long != null) return box.wrap ? math.max(long.rows, 1) : 1;
    return math.max(pieceOf(line, 0).layout.rows, 1);
  }

  /// The line, the row within it and the x of the caret at [offset].
  ({int line, int row, double x}) caretOf(int offset, CaretBias bias) {
    final doc = _model.doc;
    final line = doc.lineAt(offset);
    final column = offset - doc.lineStart(line);
    var chunk = doc.chunkAt(line, column);
    if (chunk > 0 &&
        bias == CaretBias.upstream &&
        column == doc.chunkStart(line, chunk)) {
      chunk--;
    }
    final at = pieceOf(line, chunk);
    final rect = at.layout.caretRect(column, bias);
    return (
      line: line,
      row: at.row + (rect.top / lineHeight).round(),
      x: at.left + rect.left,
    );
  }

  /// The caret position nearest [x] on row [row] of [line]; a row end
  /// that is a wrap edge takes `upstream` (B.6.2).
  CaretAt at(int line, int row, double x) {
    final long = _model.rows.longLine(line);
    var chunk = 0;
    var inPiece = row;
    if (long != null && box.wrap) {
      final found = long.chunkAtRow(row.clamp(0, math.max(long.rows, 1) - 1));
      chunk = found.chunk;
      inPiece = found.rowInChunk + (long.joined(chunk) ? 1 : 0);
      // A later chunk going on along this row holds what lies right of
      // its lead (B.2.4).
      while (chunk + 1 < long.chunkCount &&
          long.joined(chunk + 1) &&
          long.paragraphRow(chunk + 1) == row &&
          x >= pieceOf(line, chunk + 1).layout.lead) {
        chunk++;
        inPiece = 0;
      }
    } else if (long != null) {
      chunk = long.chunkAtX(x);
      inPiece = 0;
    }
    final piece = pieceOf(line, chunk);
    final rows = piece.layout.rows;
    inPiece = inPiece.clamp(0, rows - 1);
    final y = (inPiece + 0.5) * lineHeight;
    final hit = piece.layout.offsetAt(Offset(x - piece.left, y));
    final lineStart = _model.doc.lineStart(line);
    final lastChunk = long == null || chunk == long.chunkCount - 1;
    final last = !box.wrap || (inPiece >= rows - 1 && lastChunk);
    var bias = hit.bias;
    if (!last && bias == CaretBias.downstream) {
      final end = piece.layout.offsetAt(Offset(1e9, y));
      if (end.column == hit.column) bias = CaretBias.upstream;
    }
    return (offset: lineStart + hit.column, bias: bias);
  }

  /// The start of row [row] of [line].
  CaretAt rowStart(int line, int row) {
    final a = at(line, row, -1e9);
    return (offset: a.offset, bias: CaretBias.downstream);
  }

  /// The end of row [row] of [line]: `upstream` unless it is the line's
  /// last row.
  CaretAt rowEnd(int line, int row) => at(line, row, 1e9);

  /// Frees the spare measurer's paragraphs.
  void dispose() {
    _spare?.dispose();
    _spare = null;
  }
}
