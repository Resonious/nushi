import 'dart:math' as math;

import 'package:sumi/src/display/long_line_rows.dart';
import 'package:sumi/src/display/row_index.dart';
import 'package:sumi/src/layout/line_measurer.dart';
import 'package:sumi/src/render/fold_geometry.dart';
import 'package:sumi/src/render/frame.dart';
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
      final left = long.chunkLeft(c);
      _scrollX = math.max(0, left - dx);
      _sideChunks(long, line);
      if (long.chunkLeft(c) == left) break;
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
      final c = inputs.model.doc.chunkAt(line, column);
      final layout = measureChunk(long, line, c);
      at =
          long.chunkLeft(c) +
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
    var cursor = anchorCursors[anchor] ?? _index.cursorAtLine(line);
    var column = line == anchor.line
        ? (anchor.offset - doc.lineStart(line)).clamp(0, doc.lineLength(line))
        : 0;
    if (cursor.displayRows == 0) {
      // A fold hid the anchor's line: the outermost folded header hiding
      // it takes its screen y (B.8.3), so the rows around stay still.
      final header = inputs.model.folds.hiding(line)?.header;
      if (header != null) cursor = _index.cursorAtLine(header);
      // A row index out of step with the folds: the next shown line
      // holds, else the one before.
      if (cursor.displayRows == 0 && !_down(cursor)) {
        while (cursor.displayRows == 0 && _up(cursor)) {}
      }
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
    final walk = cursor.copy();
    while (down < needDown && _down(walk)) {
      final laid = _layLine(walk, fromTop: true, need: needDown - down);
      below.add(laid);
      down += laid.rows;
    }
    final above = <_Laid>[];
    var up = at.up;
    var grew = 0;
    while (up < needUp && _up(cursor)) {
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

  /// Steps [cursor] to the next shown line, past a folded block in one
  /// search (O(log n)) rather than a step a hidden line, so a scroll frame
  /// over one big fold costs what it costs over none; false at the end.
  bool _down(RowCursor cursor) {
    if (!cursor.next()) return false;
    if (cursor.displayRows != 0) return true;
    final block = inputs.model.folds.hiding(cursor.line);
    if (block == null) {
      // A row index out of step with the folds: step on.
      while (cursor.displayRows == 0) {
        if (!cursor.next()) return false;
      }
      return true;
    }
    final next = block.lastHidden + 1;
    if (next >= _index.lineCount) return false;
    cursor.moveTo(_index.cursorAtLine(next));
    return cursor.displayRows != 0 || _down(cursor);
  }

  /// Steps [cursor] to the shown line before, past a folded block to its
  /// header in one search; false at the start.
  bool _up(RowCursor cursor) {
    if (!cursor.previous()) return false;
    if (cursor.displayRows != 0) return true;
    final block = inputs.model.folds.hiding(cursor.line);
    if (block == null) {
      while (cursor.displayRows == 0) {
        if (!cursor.previous()) return false;
      }
      return true;
    }
    cursor.moveTo(_index.cursorAtLine(block.header));
    return cursor.displayRows != 0 || _up(cursor);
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
    // Chunks are added above and below the anchor's, each chunk below a
    // new one laid out again while its lead moved, so the pieces always
    // go on along each other's rows (B.2.4).
    _pinShown(long, line);
    final c = inputs.model.doc.chunkAt(line, column);
    final pieces = [_Piece(measureChunk(long, line, c))];
    var lo = c;
    int anchorRow() =>
        long.paragraphRow(c) + _rowOf(pieces[c - lo].layout, column);
    while (lo > 0 && anchorRow() - long.paragraphRow(lo) < needUp) {
      lo--;
      pieces.insert(0, _Piece(measureChunk(long, line, lo)));
      _settle(long, line, pieces, lo);
    }
    var hi = c;
    int bottom() => long.paragraphRow(hi) + pieces.last.layout.rows;
    while (hi + 1 < long.chunkCount && bottom() - anchorRow() < needDown) {
      hi++;
      pieces.add(_Piece(measureChunk(long, line, hi)));
    }
    _chipRow(cursor, pieces.last.layout, last: hi == long.chunkCount - 1);
    final anchor = pieces[c - lo];
    final r = _rowOf(anchor.layout, column);
    final at = anchorRow();
    return (
      laid: _Laid(cursor, pieces, long, wrapped: true),
      piece: anchor,
      rowInPiece: r,
      up: at - long.paragraphRow(lo),
      down: bottom() + (hi == long.chunkCount - 1 ? cursor.chipRow : 0) - at,
    );
  }

  /// Pins the chunks of long [line] the last layout showed inside the
  /// viewport, so what is on screen keeps its rows (B.2.4).
  void _pinShown(LongLineRows long, int line) {
    final h = inputs.geometry.size.height;
    var from = long.chunkCount;
    var to = -1;
    for (final p in inputs.place.rows.pieces) {
      if (p.line != line || p.top >= h || p.top + p.rows * _lh <= 0) continue;
      from = math.min(from, p.chunk);
      to = math.max(to, p.chunk);
    }
    long.pinShown(from, to);
  }

  /// Lays out again the pieces of long [line] after its first, chunk
  /// [first], whose lead is no longer the one they were laid out with,
  /// down to the first that kept it.
  void _settle(LongLineRows long, int line, List<_Piece> pieces, int first) {
    for (var i = 1; i < pieces.length; i++) {
      if (pieces[i].layout.lead == long.leadOf(first + i)) break;
      pieces[i] = _Piece(measureChunk(long, line, first + i));
    }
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
      _chipRow(cursor, layout, last: true);
      return _Laid(cursor, [_Piece(layout)], null, wrapped: _wrap);
    }
    if (!_wrap) {
      cursor.setChipRow(0);
      return _Laid(cursor, _sideChunks(long, line), long, wrapped: false);
    }
    _pinShown(long, line);
    final n = long.chunkCount;
    final pieces = <_Piece>[];
    var first = fromTop ? 0 : n;
    while (pieces.length < n &&
        (pieces.isEmpty || _rowsOf(long, pieces, first) < need)) {
      if (fromTop) {
        pieces.add(_Piece(measureChunk(long, line, pieces.length)));
      } else {
        first--;
        pieces.insert(0, _Piece(measureChunk(long, line, first)));
        _settle(long, line, pieces, first);
      }
    }
    _chipRow(
      cursor,
      pieces.last.layout,
      last: pieces.last.layout.chunk == n - 1,
    );
    return _Laid(cursor, pieces, long, wrapped: true);
  }

  /// Records whether [cursor]'s line's fold chip takes a row of its own
  /// (B.8.2), from its last piece [layout] when that is the line's [last]
  /// one: only a folded header's, and only while wrapping. Asks the folds
  /// once (O(log F)) and writes only a change.
  void _chipRow(RowCursor cursor, MeasuredLine layout, {required bool last}) {
    if (!last) return;
    final folded = inputs.model.folds.at(cursor.line) != null;
    cursor.setChipRow(
      folded
          ? chipRowOf(
              lastRowWidth: lastRowEnd(layout),
              wrapWidth: inputs.wrapWidth,
              chipWidth: chipWidth(inputs.metrics),
            )
          : 0,
    );
  }

  /// Rows [pieces] of [long], from chunk [first] on, show together.
  static int _rowsOf(LongLineRows long, List<_Piece> pieces, int first) {
    final last = first + pieces.length - 1;
    return long.paragraphRow(last) +
        pieces.last.layout.rows -
        long.paragraphRow(first);
  }

  /// The chunks of unwrapped long [line] crossing the text area at the
  /// walk's horizontal offset, laid out and measured, at their x; the
  /// last chunk when the offset is past the line's end.
  List<_Piece> _sideChunks(LongLineRows long, int line) {
    final x = _scrollX;
    final right = x + inputs.geometry.textWidth;
    final pieces = <_Piece>[];
    var c = long.chunkAtX(x);
    var left = long.chunkLeft(c);
    for (; c < long.chunkCount && left < right; c++) {
      final layout = measureChunk(long, line, c);
      if (left + long.chunkWidth(c) > x) pieces.add(_Piece(layout, left));
      left += long.chunkWidth(c);
    }
    if (pieces.isEmpty) {
      final last = long.chunkCount - 1;
      pieces.add(_Piece(measureChunk(long, line, last), long.chunkLeft(last)));
    }
    return pieces;
  }

  /// Lays out [chunk] of long [line] at its lead, recording its rows and
  /// where its last row ends (wrapped) or its width (unwrapped) when they
  /// are not what the index holds.
  MeasuredLine measureChunk(LongLineRows long, int line, int chunk) {
    final layout = inputs.measurer.layout(
      line,
      chunk: chunk,
      width: inputs.wrapWidth,
    );
    long.setMeasured(
      chunk,
      layout.rows,
      widthPx: _wrap ? null : layout.widthPx,
      lead: layout.lead,
      endX: _wrap ? layout.endX : null,
    );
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
    : display = cursor.displayRows,
      _chip = cursor.chipRow;

  /// Rows the line shows after its measures, a fold chip's own row
  /// included.
  final int display;

  /// A folded header's chip row (0 or 1), below its last piece.
  final int _chip;

  final List<_Piece> pieces;
  final LongLineRows? _long;

  /// Whether the line wraps (an unwrapped long line's chunks share a row).
  final bool wrapped;

  /// The line's first row, set when the walk places it.
  int row = 0;

  /// Rows the laid-out pieces show; a chunk going on along its previous
  /// chunk's last row adds the rest of its rows.
  int get rows {
    if (!wrapped) return 1;
    final long = _long;
    if (long == null) return pieces.first.layout.rows + _chip;
    final lastChunk = pieces.last.layout.chunk == long.chunkCount - 1;
    return rowOf(pieces.last) +
        pieces.last.layout.rows +
        (lastChunk ? _chip : 0) -
        rowOf(pieces.first);
  }

  /// [piece]'s first row within the line.
  int rowOf(_Piece piece) {
    final long = _long;
    return long == null || !wrapped ? 0 : long.paragraphRow(piece.layout.chunk);
  }
}
