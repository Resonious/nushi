import 'dart:math' as math;

import 'package:sumi/src/display/long_line_rows.dart';
import 'package:sumi/src/display/row_index.dart';
import 'package:sumi/src/layout/line_measurer.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/scroll/chunks.dart';
import 'package:sumi/src/state/selection.dart';

/// Rows laid out above and below the viewport (B.2.1).
const int overscanRows = 10;

/// The cursor an anchor was found with, so the walk starts from it with
/// no second search (B-SCROLL-2).
final Expando<RowCursor> anchorCursors = Expando('anchor cursor');

/// What a walk decided beyond its rows: the line it held (the anchor's,
/// or the next shown one when a fold hid it), the anchor's row after this
/// layout's measures, the rows from the anchor row to its piece's end,
/// and the horizontal offset its chunks were chosen at.
typedef WalkResult = ({int line, int anchorRow, int span, double scrollX});

/// One layout's row walk (B.2, B.5.1): from the anchor's line it lays out
/// lines, or long lines' chunks, down to the viewport's bottom and up to
/// its top, overscan included, writing each measured line's rows, and
/// places every piece from the anchor's row after those writes. The lines
/// between the anchor and the viewport's edges are measured in this pass,
/// so a correction lands in the next cycle with nothing left to measure
/// (at most two cycles). Unwrapped, a long line's chunks sit side by side
/// and only those crossing the text area are laid out (B.2.6).
final class RowWalk {
  /// A walk of one layout pass.
  new(this.inputs)
    : _index = inputs.model.rows,
      _lh = inputs.geometry.lineHeight;

  /// The layout's inputs.
  final LayoutInputs inputs;

  final RowIndex _index;
  final double _lh;
  double _scrollX = 0;

  bool get _wrap => inputs.wrap;

  /// The horizontal offset that keeps [chunk] of long [line] [dx] from the
  /// text area's left edge, after laying out the chunks that offset shows:
  /// a chunk left of it measured off its estimate moves the offset by the
  /// difference, so nothing on screen moves (B.2.6, B-LONG-4).
  double holdSide(int line, int chunk, double dx) {
    final long = _index.longLine(line);
    if (long == null) return _scrollX;
    final c = chunk.clamp(0, long.chunkCount - 1);
    for (var i = 0; i < 4; i++) {
      final left = chunkLeft(long, c);
      _scrollX = math.max(0, left - dx);
      _sideChunks(long, line);
      if (chunkLeft(long, c) == left) break;
    }
    return _scrollX;
  }

  /// [x], moved the least so the caret at [column] of [line] is inside
  /// the text area with two columns to spare (B.5.3, unwrapped).
  double revealSide(int line, int column, double x) {
    final long = _index.longLine(line);
    final double at;
    if (long == null) {
      final layout = inputs.measurer.layout(line);
      if (!_index.isMeasured(line)) {
        _index.setMeasured(line, 1, widthPx: layout.widthPx);
      }
      at = layout.caretRect(column, CaretBias.downstream).left;
    } else {
      final c = chunkAt(chunkStarts(inputs.model.doc, line), column);
      final layout = measureChunk(long, line, c);
      at =
          chunkLeft(long, c) +
          layout.caretRect(column, CaretBias.downstream).left;
    }
    final spare = 2 * inputs.metrics.narrowAdvance;
    final width = inputs.geometry.textWidth;
    var next = x;
    if (at - spare < next) {
      next = at - spare;
    } else if (at + spare > next + width) {
      next = at + spare - width;
    }
    return _scrollX = math.max(0, next);
  }

  /// Walks from [anchor]; [scrollX] is the horizontal offset an unwrapped
  /// long line's chunks are chosen at.
  (RowsInView, WalkResult) run(ScrollAnchor anchor, double scrollX) {
    _scrollX = scrollX;
    final doc = inputs.model.doc;
    var line = anchor.line.clamp(0, doc.lineCount - 1);
    final cursor = anchorCursors[anchor] ?? _index.cursorAtLine(line);
    var column = line == anchor.line
        ? (anchor.offset - doc.lineStart(line)).clamp(0, doc.lineLength(line))
        : 0;
    if (cursor.displayRows == 0) {
      // A fold hid the anchor's line: the next shown line holds, else the
      // one before.
      while (cursor.displayRows == 0 && cursor.next()) {}
      while (cursor.displayRows == 0 && cursor.previous()) {}
      line = cursor.line;
      column = 0;
    }
    final h = inputs.geometry.size.height;
    final needUp = math.max(0, (anchor.dy / _lh).ceil()) + overscanRows;
    final needDown = math.max(1, ((h - anchor.dy) / _lh).ceil()) + overscanRows;

    final start = cursor.row;
    final at = _layAnchor(cursor, column, needUp, needDown);
    final below = <_Laid>[at.laid];
    var down = at.down;
    var steps = 0;
    while (down < needDown && cursor.next()) {
      steps++;
      if (cursor.displayRows == 0) continue;
      final laid = _layLine(cursor, fromTop: true, need: needDown - down);
      below.add(laid);
      down += laid.rows;
    }
    for (var i = 0; i < steps; i++) {
      cursor.previous();
    }
    final above = <_Laid>[];
    var up = at.up;
    var grew = 0;
    while (up < needUp && cursor.previous()) {
      if (cursor.displayRows == 0) continue;
      final before = cursor.displayRows;
      final laid = _layLine(cursor, fromTop: false, need: needUp - up);
      grew += laid.display - before;
      above.add(laid);
      up += laid.rows;
    }

    // Rows of lines above the anchor's moved by what this walk measured;
    // every piece is placed from the anchor's line after those writes.
    final lineRow = start + grew;
    var row = lineRow;
    for (final laid in above) {
      row -= laid.display;
      laid.row = row;
    }
    row = lineRow;
    for (final laid in below) {
      laid.row = row;
      row += laid.display;
    }
    final g = inputs.geometry;
    final pieces = <RowInView>[
      for (final laid in [...above.reversed, ...below])
        for (final p in laid.pieces)
          RowInView(
            layout: p.layout,
            row: laid.row + laid.rowOf(p),
            top: g.rowTop(laid.row + laid.rowOf(p)),
            left: p.left,
          ),
    ];
    return (
      RowsInView(pieces),
      (
        line: line,
        anchorRow: lineRow + at.laid.rowOf(at.piece) + at.rowInPiece,
        span: at.piece.layout.rows - at.rowInPiece,
        scrollX: _scrollX,
      ),
    );
  }

  /// Lays out the anchor's line: the piece holding [column], then, for a
  /// wrapped long line, the chunks around it the walk needs.
  ({_Laid laid, _Piece piece, int rowInPiece, int up, int down}) _layAnchor(
    RowCursor cursor,
    int column,
    int needUp,
    int needDown,
  ) {
    final long = cursor.longLine;
    final line = cursor.line;
    if (long == null || !_wrap) {
      final laid = _layLine(cursor, fromTop: true, need: needDown);
      final piece = laid.pieces.firstWhere(
        (p) => p.layout.start + p.layout.length >= column,
        orElse: () => laid.pieces.last,
      );
      final r = _rowOf(piece.layout, column);
      return (
        laid: laid,
        piece: piece,
        rowInPiece: r,
        up: r,
        down: laid.rows - r,
      );
    }
    final c = chunkAt(chunkStarts(inputs.model.doc, line), column);
    final anchor = _Piece(measureChunk(long, line, c));
    final r = _rowOf(anchor.layout, column);
    final pieces = [anchor];
    var up = r;
    for (var k = c - 1; k >= 0 && up < needUp; k--) {
      final p = _Piece(measureChunk(long, line, k));
      pieces.insert(0, p);
      up += p.layout.rows;
    }
    var down = anchor.layout.rows - r;
    for (var k = c + 1; k < long.chunkCount && down < needDown; k++) {
      final p = _Piece(measureChunk(long, line, k));
      pieces.add(p);
      down += p.layout.rows;
    }
    return (
      laid: _Laid(cursor, pieces, long, wrapped: true),
      piece: anchor,
      rowInPiece: r,
      up: up,
      down: down,
    );
  }

  /// Lays out [cursor]'s line, or for a wrapped long line its chunks from
  /// the top ([fromTop]) or the bottom until [need] rows are covered.
  _Laid _layLine(RowCursor cursor, {required bool fromTop, required int need}) {
    final long = cursor.longLine;
    final line = cursor.line;
    if (long == null) {
      final layout = inputs.measurer.layout(line, width: inputs.wrapWidth);
      if (!cursor.isMeasured || cursor.ownRows != layout.rows) {
        cursor.setMeasured(layout.rows, widthPx: _wrap ? null : layout.widthPx);
      }
      return _Laid(cursor, [_Piece(layout)], null, wrapped: _wrap);
    }
    if (!_wrap) {
      return _Laid(cursor, _sideChunks(long, line), long, wrapped: false);
    }
    final pieces = <_Piece>[];
    var rows = 0;
    final n = long.chunkCount;
    for (var i = 0; i < n && rows < need; i++) {
      final p = _Piece(measureChunk(long, line, fromTop ? i : n - 1 - i));
      fromTop ? pieces.add(p) : pieces.insert(0, p);
      rows += p.layout.rows;
    }
    return _Laid(cursor, pieces, long, wrapped: true);
  }

  /// The chunks of unwrapped long [line] crossing the text area at the
  /// walk's horizontal offset, laid out and measured, at their x; the
  /// last chunk when the offset is past the line's end.
  List<_Piece> _sideChunks(LongLineRows long, int line) {
    final x = _scrollX;
    final right = x + inputs.geometry.textWidth;
    final pieces = <_Piece>[];
    var left = 0.0;
    for (var c = 0; c < long.chunkCount && left < right; c++) {
      if (left + long.chunkWidth(c) > x) {
        final layout = measureChunk(long, line, c);
        if (left + long.chunkWidth(c) > x) pieces.add(_Piece(layout, left));
      }
      left += long.chunkWidth(c);
    }
    if (pieces.isEmpty) {
      final last = long.chunkCount - 1;
      pieces.add(_Piece(measureChunk(long, line, last), chunkLeft(long, last)));
    }
    return pieces;
  }

  /// Lays out [chunk] of long [line], recording its rows (wrapped) or
  /// width (unwrapped) when they are not what the index holds.
  MeasuredLine measureChunk(LongLineRows long, int line, int chunk) {
    final layout = inputs.measurer.layout(
      line,
      chunk: chunk,
      width: inputs.wrapWidth,
    );
    final same = _wrap
        ? long.chunkRows(chunk) == layout.rows
        : long.chunkWidth(chunk) == layout.widthPx;
    if (!long.chunkMeasured(chunk) || !same) {
      long.setMeasured(
        chunk,
        layout.rows,
        widthPx: _wrap ? null : layout.widthPx,
      );
    }
    return layout;
  }

  /// The row of [layout] holding the caret at [column] (0 unwrapped).
  int _rowOf(MeasuredLine layout, int column) {
    if (!_wrap) return 0;
    final rect = layout.caretRect(
      column.clamp(layout.start, layout.start + layout.length),
      CaretBias.downstream,
    );
    return (rect.top / _lh).round().clamp(0, layout.rows - 1);
  }
}

/// One laid-out piece: a line, or a long line's chunk, and its x from the
/// text's column 0 (non-zero only for an unwrapped long line's chunks).
final class _Piece {
  new(this.layout, [this.left = 0]);

  final MeasuredLine layout;
  final double left;
}

/// The pieces of one line the walk laid out.
final class _Laid {
  new(RowCursor cursor, this.pieces, this._long, {required this.wrapped})
    : display = cursor.displayRows;

  /// Rows the line shows after its measures.
  final int display;

  final List<_Piece> pieces;
  final LongLineRows? _long;

  /// Whether the line wraps (an unwrapped long line's chunks share a row).
  final bool wrapped;

  /// The line's first row, set when the walk places it.
  int row = 0;

  /// Rows of the laid-out pieces.
  int get rows {
    if (!wrapped) return 1;
    var n = 0;
    for (final p in pieces) {
      n += p.layout.rows;
    }
    return n;
  }

  /// [piece]'s first row within the line.
  int rowOf(_Piece piece) {
    final long = _long;
    return long == null || !wrapped ? 0 : long.rowOfChunk(piece.layout.chunk);
  }
}
