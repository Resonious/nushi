import 'dart:math' as math;
import 'dart:ui';

import 'package:sumi/src/layout/line_layout.dart';
import 'package:sumi/src/layout/line_measurer.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';

/// One piece of a line as laid out: its layout, its first row within the
/// line and its x from the text's column 0.
typedef LinePiece = ({MeasuredLine layout, int row, double left});

/// A caret position and the side of a wrap edge it draws on.
typedef CaretAt = ({int offset, CaretBias bias});

/// The visual rows of the box's lines, for the moves and hits that think
/// in rows (B.6.2, B.9.3): which row a caret is on, its x, and what lies
/// at an x on a row. Lines in view come from the last layout; a line out
/// of view is laid out once by a spare measurer, dropped by [dispose].
final class TextRows {
  /// The rows of [box], which has laid out at least once.
  new(this.box);

  /// The render box.
  final RenderCodeText box;

  LineMeasurer? _spare;
  final Map<int, List<LinePiece>> _pieces = {};

  CodeModel get _model => box.controller.model;

  /// `lh`.
  double get lineHeight => box.geometry!.lineHeight;

  /// [line]'s pieces, in order.
  List<LinePiece> piecesOf(int line) =>
      _pieces[line] ??= _laidOut(line) ?? _measure(line);

  List<LinePiece>? _laidOut(int line) {
    final mine = [
      for (final p in box.rowsInView.pieces)
        if (p.line == line) p,
    ];
    if (mine.isEmpty) return null;
    final top = mine.first.top;
    return [
      for (final p in mine)
        (
          layout: p.layout,
          row: ((p.top - top) / lineHeight).round(),
          left: p.left,
        ),
    ];
  }

  List<LinePiece> _measure(int line) {
    final metrics = box.metrics!;
    final spare = _spare ??= newLineMeasurer(_model, box.controller.highlights)
      ..configure(theme: box.theme, metrics: metrics, tabSize: _model.tabSize);
    final doc = _model.doc;
    final count = doc.isLongLine(line) ? doc.lineChunks(line).length : 1;
    final width = box.wrap ? box.geometry!.textWidth : null;
    final out = <LinePiece>[];
    var row = 0;
    var left = 0.0;
    for (var c = 0; c < count; c++) {
      final layout = spare.layout(line, chunk: c, width: width);
      out.add((layout: layout, row: box.wrap ? row : 0, left: left));
      if (box.wrap) {
        row += layout.rows;
      } else {
        left += layout.widthPx;
      }
    }
    return out;
  }

  /// The rows [line] takes.
  int rowsOf(int line) {
    var rows = 0;
    for (final p in piecesOf(line)) {
      rows = math.max(rows, p.row + p.layout.rows);
    }
    return math.max(rows, 1);
  }

  /// The line, the row within it and the x of the caret at [offset].
  ({int line, int row, double x}) caretOf(int offset, CaretBias bias) {
    final doc = _model.doc;
    final line = doc.lineAt(offset);
    final column = offset - doc.lineStart(line);
    final pieces = piecesOf(line);
    var at = pieces.first;
    for (final p in pieces) {
      final l = p.layout;
      if (column < l.start || column > l.start + l.length) continue;
      at = p;
      if (column < l.start + l.length || bias == CaretBias.upstream) break;
    }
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
    final pieces = piecesOf(line);
    final onRow = [
      for (final p in pieces)
        if (row >= p.row && row < p.row + p.layout.rows) p,
    ];
    var piece = onRow.isEmpty ? pieces.last : onRow.first;
    for (final p in onRow) {
      if (x >= p.left) piece = p;
    }
    final inPiece = row - piece.row;
    final y = (inPiece + 0.5) * lineHeight;
    final hit = piece.layout.offsetAt(Offset(x - piece.left, y));
    final lineStart = _model.doc.lineStart(line);
    final last =
        inPiece >= piece.layout.rows - 1 && identical(piece, pieces.last);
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
    _pieces.clear();
  }
}
