// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:typed_data';

import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/display/fenwick.dart';
import 'package:sumi/src/display/long_line_rows.dart';
import 'package:sumi/src/display/max_tree.dart';
import 'package:sumi/src/display/row_blocks.dart';
import 'package:sumi/src/display/wrap_metrics.dart';
import 'package:sumi/src/fold/fold_state.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/long_line.dart';

/// Integer rows of every line, folds and wrap baked in; row to line in one
/// search (A.9). Internal: Part B reaches it through `src/`.
///
/// Blocks of 32 to 128 lines (target 64) hold per-line typed arrays
/// (`display` Int32, `own` Int32 with the top bit for measured, `cells`
/// Uint32: narrow cells in the low 16 bits, wide clusters in the high 16,
/// `0xFFFFFFFF` for a long line), about 12 bytes a line; two Int32List
/// Fenwick trees run over the block sums (rows and lines), and the blocks'
/// widest estimated pixel widths sit in a max segment tree.
/// `display(line) = hidden ? 0 : own(line) + chipRow(line)`; the chip row
/// rides in bit 30 of `own`, so it survives a fold hiding its line. Writes
/// and reads are counted (CoreStats.indexWrites, indexReads,
/// rowsEstimated): typed-array element writes, as the probe counted them.
final class RowIndex {
  /// Builds from [doc] with cells from line lengths (exact for ASCII
  /// without tabs); [setCells] replaces them when the worker's scan lands.
  /// `CodeModel` builds it with `WrapMetrics.unmeasured`; the view calls
  /// the model's `setWrapMetrics` once it has measured (B.2.2). Exact
  /// cells of edited lines count tabs to stops every `tabSize` cells (A.6;
  /// A.9 names no tab size, so it is given here).
  new(CodeDocument doc, WrapMetrics metrics, {this._tabSize = 4})
    : _metrics = metrics {
    final lines = lineEntries(
      doc,
      0,
    ).map((e) => freshLine(e, _metrics, _tabSize, exact: false));
    _blocks = fillBlocks(lines, blockSizes(doc.lineCount), _metrics);
    _reindex(0);
    _rebuildTrees();
    _widest = MaxTree.build([for (final b in _blocks) b.widest]);
  }

  WrapMetrics _metrics;
  int _tabSize;
  List<RowBlock> _blocks = const [];
  Fenwick _rowTree = Fenwick.build(const []);
  Fenwick _lineTree = Fenwick.build(const []);
  MaxTree _widest = MaxTree.build(const []);

  /// Whether [_widest] no longer matches the blocks (their number changed);
  /// the next [maxLinePx] rebuilds it.
  bool _widestStale = false;
  int _lineCount = 0;
  int _totalRows = 0;

  /// Lines indexed: the document's line count.
  int get lineCount => _lineCount;

  /// Rows of every visible line.
  int get totalRows => _totalRows;

  /// First row of [line]; a hidden line answers its row position (rows
  /// above it).
  int rowOfLine(int line) {
    final (:block, :slot) = _locate(line);
    var row = _rowTree.prefix(block);
    final display = _blocks[block].display;
    for (var i = 0; i < slot; i++) {
      row += display[i];
    }
    return row;
  }

  /// The line showing [row] (0 <= row < totalRows) and the row within it;
  /// hidden lines are never answered.
  ({int line, int rowInLine}) lineAtRow(int row) {
    RangeError.checkValueInInterval(row, 0, _totalRows - 1, 'row');
    final at = _rowTree.find(row);
    final b = _blocks[at.index];
    var left = at.offset;
    var slot = 0;
    while (left >= b.display[slot]) {
      left -= b.display[slot];
      slot++;
    }
    return (line: _lineTree.prefix(at.index) + slot, rowInLine: left);
  }

  /// Rows [line] contributes on screen: 0 when hidden.
  int displayRows(int line) {
    final (:block, :slot) = _locate(line);
    return _blocks[block].display[slot];
  }

  /// [line]'s wrap rows unfolded: the estimate, or measured.
  int ownRows(int line) {
    final (:block, :slot) = _locate(line);
    return rowsOf(_blocks[block].own[slot]);
  }

  /// Whether [line]'s rows were measured at the current metrics.
  bool isMeasured(int line) {
    final (:block, :slot) = _locate(line);
    return _blocks[block].own[slot] < 0;
  }

  /// Widest line in pixels for the unwrapped extent: per-block maxima of
  /// the estimate, raised by measured widths, kept in a max segment tree.
  /// O(1); counted in indexReads. After a splice that changed the number
  /// of blocks the first read rebuilds the tree.
  double get maxLinePx {
    if (_widestStale) {
      _widest = MaxTree.build([for (final b in _blocks) b.widest]);
      _widestStale = false;
    }
    CoreStats.indexReads++;
    return _widest.root;
  }

  /// Records [line]'s laid-out rows, and its width when unwrapped (Part B,
  /// after layout). At most 1 + 2b index writes plus the segment tree's
  /// ⌈log2 B⌉ + 1 (RW2, RW11). A long line is measured per chunk, through
  /// [longLine].
  void setMeasured(int line, int rows, {double? widthPx}) {
    final (:block, :slot) = _locate(line);
    _measureAt(_blocks[block], slot, line, rows, widthPx);
  }

  /// A cursor at [line] for walking lines in order (the view's row walk):
  /// one search to make, none a step or a measure.
  RowCursor cursorAtLine(int line) {
    final (:block, :slot) = _locate(line);
    var row = _rowTree.prefix(block);
    final display = _blocks[block].display;
    for (var i = 0; i < slot; i++) {
      row += display[i];
    }
    return RowCursor._(this, block, slot, line, row);
  }

  /// A cursor at the line showing [row] (0 <= row < totalRows), and the
  /// row within that line: [lineAtRow] with a cursor.
  ({RowCursor cursor, int rowInLine}) cursorAtRow(int row) {
    RangeError.checkValueInInterval(row, 0, _totalRows - 1, 'row');
    final at = _rowTree.find(row);
    final b = _blocks[at.index];
    var left = at.offset;
    var slot = 0;
    while (left >= b.display[slot]) {
      left -= b.display[slot];
      slot++;
    }
    final line = _lineTree.prefix(at.index) + slot;
    return (
      cursor: RowCursor._(this, at.index, slot, line, row - left),
      rowInLine: left,
    );
  }

  void _measureAt(RowBlock b, int slot, int line, int rows, double? widthPx) {
    RangeError.checkValueInInterval(rows, 1, rowsMask, 'rows');
    if (b.cells[slot] == longCells) {
      throw ArgumentError.value(line, 'line', 'a long line: use longLine');
    }
    _setOwn(b, slot, rows | (b.own[slot] & chipBit) | measuredBit);
    if (widthPx != null) _raise(b, widthPx);
  }

  /// Records whether a folded header's chip takes a row of its own (0 or
  /// 1).
  void setChipRow(int line, int chipRow) {
    RangeError.checkValueInInterval(chipRow, 0, 1, 'chipRow');
    final (:block, :slot) = _locate(line);
    final b = _blocks[block];
    final own = b.own[slot];
    _setOwn(b, slot, chipRow == 1 ? own | chipBit : own & ~chipBit);
  }

  /// Replaces cells from [fromLine] on (worker results), with long lines'
  /// per-chunk cells (packed by `CellRun.packChunks`, keyed by line),
  /// re-estimating unmeasured lines.
  void setCells(
    int fromLine,
    Uint32List cells, {
    Map<int, Uint32List> chunkCells = const {},
  }) {
    if (cells.isEmpty) return;
    RangeError.checkValueInInterval(
      fromLine + cells.length,
      fromLine + 1,
      _lineCount,
      'cells',
    );
    var (:block, :slot) = _locate(fromLine);
    final touched = <RowBlock, int>{};
    for (var i = 0; i < cells.length; i++, slot++) {
      if (slot == _blocks[block].length) {
        block++;
        slot = 0;
      }
      final b = _blocks[block];
      touched.putIfAbsent(b, () => b.rows);
      final long = b.longs?[slot];
      if (long != null) {
        final packed = chunkCells[fromLine + i];
        if (packed != null) long.setRuns(packed);
        _writeOwn(b, slot, longOwn(long, b.own[slot]));
        _raise(b, long.width, tree: false);
      } else if (cells[i] != longCells) {
        b.cells[slot] = cells[i];
        CoreStats.indexWrites++;
        final own = b.own[slot];
        if (own >= 0) {
          _writeOwn(b, slot, estimateOwn(cells[i], _metrics) | own & chipBit);
        }
        _raise(b, pxOf(cells[i], _metrics), tree: false);
      }
    }
    _settle(touched);
  }

  /// New metrics (resize, gutter growth, wrap toggle, text size): every
  /// estimate recomputed, measured bits cleared. 2n + 2B writes.
  void setMetrics(WrapMetrics metrics) {
    final advances =
        metrics.narrowAdvance != _metrics.narrowAdvance ||
        metrics.wideAdvance != _metrics.wideAdvance;
    _metrics = metrics;
    for (final b in _blocks) {
      for (var i = 0; i < b.length; i++) {
        final long = b.longs?[i];
        long?.setMetrics(metrics);
        final chip = b.own[i] & chipBit;
        final own = long != null ? long.rows : estimateOwn(b.cells[i], metrics);
        b.own[i] = own | chip;
        if (b.display[i] != 0) b.display[i] = own + (chip == 0 ? 0 : 1);
      }
      CoreStats.indexWrites += 2 * b.length;
      b.sum();
      if (advances) b.widest = b.estimatedWidest(metrics);
    }
    _rebuildTrees();
    _widestStale = _widestStale || advances;
  }

  /// A new tab size for the exact cells of later edits; the model then
  /// asks the worker for every line's cells again.
  void setTabSize(int tabSize) {
    if (tabSize < 1) throw RangeError.range(tabSize, 1, null, 'tabSize');
    _tabSize = tabSize;
    for (final b in _blocks) {
      for (final long in b.longs?.values ?? const <LongLineRows>[]) {
        long.setTabSize(tabSize);
      }
    }
  }

  /// Through a change: shifts and replaces lines per [splices], cells for
  /// new lines from [after] (exact per touched chunk for a splice of at
  /// most 64 lines, lengths above that). New lines are shown; the fold
  /// change that follows ([applyFolds]) hides what it hides.
  void applySplices(LineSplices splices, CodeDocument after) {
    final list = splices.list;
    var delta = splices.delta;
    for (var i = list.length - 1; i >= 0; i--) {
      final s = list[i];
      delta -= s.newCount - s.oldCount;
      _splice(s, after, s.fromLine + delta);
    }
  }

  /// Folds changed: `display` rewritten for the lines whose visibility
  /// changed. A line's `display` is 0 exactly when [before] hides it
  /// (carried through every splice since, a splice's new lines shown), so
  /// when [after] says how it was made from [before] (`FoldState.change`)
  /// only its ranges are read again, at O(log F) a hidden run plus their
  /// lines; otherwise every line is (Fold all, Unfold all).
  void applyFolds(FoldState before, FoldState after) {
    if (_lineCount == 0) return;
    final touched = <RowBlock, int>{};
    final change = after.change;
    if (change != null && change.from == before.id) {
      final regions = change.regions;
      for (var i = 0; i < regions.length; i += 2) {
        final first = regions[i] < 0 ? 0 : regions[i];
        final last = regions[i + 1] < _lineCount
            ? regions[i + 1]
            : _lineCount - 1;
        // A region's line before is the header of a fold that left, or a
        // line no fold changed: either keeps a chip row only if folded.
        if (first > 0 && first <= last && after.at(first - 1) == null) {
          _dropChip(first - 1, touched);
        }
        _refold(after, first, last, touched);
      }
    } else {
      // Few lines hold a chip row (the folded headers laid out), so the
      // walk reads every line and asks the folds only for those.
      var line = 0;
      for (final b in _blocks) {
        for (var slot = 0; slot < b.length; slot++, line++) {
          if (b.own[slot] & chipBit != 0 && after.at(line) == null) {
            _dropChip(line, touched);
          }
        }
      }
      _refold(after, 0, _lineCount - 1, touched);
    }
    _settle(touched, widths: false);
  }

  /// The chunk rows of a long line, or null.
  LongLineRows? longLine(int line) {
    final (:block, :slot) = _locate(line);
    return _blocks[block].longs?[slot];
  }

  /// Bytes of the per-line arrays, summed from their lengths (RW10).
  int get debugLineBytes {
    var bytes = 0;
    for (final b in _blocks) {
      bytes +=
          b.display.lengthInBytes + b.own.lengthInBytes + b.cells.lengthInBytes;
    }
    return bytes;
  }

  /// Blocks in the index (the B of the cost bounds).
  int get debugBlockCount => _blocks.length;

  /// Null when every block holds 32 to 128 lines (a lone block may hold
  /// fewer) and the block sums agree with the lines, else a description of
  /// the first fault (RW1).
  String? debugShapeError() {
    var lines = 0;
    var rows = 0;
    for (var i = 0; i < _blocks.length; i++) {
      final b = _blocks[i];
      final lone = _blocks.length == 1;
      if (b.length > blockMax || (!lone && b.length < blockMin)) {
        return 'block $i holds ${b.length} lines';
      }
      final rowsBefore = b.rows;
      if (b.sum() != rowsBefore) return 'block $i sums to ${b.rows} rows';
      if (b.index != i) return 'block $i is numbered ${b.index}';
      if (_rowTree.prefix(i) != rows || _lineTree.prefix(i) != lines) {
        return 'the trees disagree at block $i';
      }
      lines += b.length;
      rows += b.rows;
    }
    if (lines != _lineCount || rows != _totalRows) {
      return 'totals: $lines lines, $rows rows';
    }
    return null;
  }

  ({int block, int slot}) _locate(int line) {
    RangeError.checkValueInInterval(line, 0, _lineCount - 1, 'line');
    final at = _lineTree.find(line);
    return (block: at.index, slot: at.offset);
  }

  /// Writes [own] for a line and its display when shown; the sums follow.
  void _setOwn(RowBlock b, int slot, int own) {
    final old = b.rows;
    _writeOwn(b, slot, own);
    _rowTree.add(b.index, b.rows - old);
    _totalRows += b.rows - old;
  }

  /// Writes [own] and a shown line's display, keeping the block's sum.
  void _writeOwn(RowBlock b, int slot, int own) {
    b.own[slot] = own;
    CoreStats.indexWrites++;
    final shown = b.display[slot];
    if (shown == 0) return;
    final next = shownRows(own);
    if (next == shown) return;
    b.display[slot] = next;
    b.rows += next - shown;
    CoreStats.indexWrites++;
  }

  /// Raises [b]'s widest line to [px], and the tree with it unless the
  /// caller settles the tree itself.
  void _raise(RowBlock b, double px, {bool tree = true}) {
    if (px <= b.widest) return;
    b.widest = px;
    if (tree && !_widestStale) _widest.set(b.index, px);
  }

  /// Clears the chip row of [line], no longer a folded header (B.8.2):
  /// its rows are its own again (B-FOLD-3).
  void _dropChip(int line, Map<RowBlock, int> touched) {
    final (:block, :slot) = _locate(line);
    final b = _blocks[block];
    final own = b.own[slot];
    if (own & chipBit == 0) return;
    touched.putIfAbsent(b, () => b.rows);
    _writeOwn(b, slot, own & ~chipBit);
  }

  /// Lines [first] to [last] shown or hidden as [folds] has them.
  void _refold(
    FoldState folds,
    int first,
    int last,
    Map<RowBlock, int> touched,
  ) {
    if (first > last) return;
    var at = first;
    folds.eachHiddenRun(first, last, (a, b) {
      if (a > at) _show(at, a - 1, touched, shown: true);
      _show(a, b, touched, shown: false);
      at = b + 1;
    });
    if (at <= last) _show(at, last, touched, shown: true);
  }

  /// Shows ([shown]) or hides lines [first] to [last].
  void _show(
    int first,
    int last,
    Map<RowBlock, int> touched, {
    required bool shown,
  }) {
    var (:block, :slot) = _locate(first);
    for (var line = first; line <= last; line++, slot++) {
      if (slot == _blocks[block].length) {
        block++;
        slot = 0;
      }
      final b = _blocks[block];
      touched.putIfAbsent(b, () => b.rows);
      final next = shown ? shownRows(b.own[slot]) : 0;
      if (b.display[slot] == next) continue;
      b.rows += next - b.display[slot];
      b.display[slot] = next;
      CoreStats.indexWrites++;
    }
  }

  /// Brings the row tree, the total and (with [widths]) the widest tree
  /// up to date for [touched] blocks (each with its rows before): point
  /// updates, or one rebuild when that writes less.
  void _settle(Map<RowBlock, int> touched, {bool widths = true}) {
    var delta = 0;
    for (final MapEntry(key: b, value: old) in touched.entries) {
      delta += b.rows - old;
    }
    _totalRows += delta;
    if (touched.length * _log2(_blocks.length + 1) > _blocks.length) {
      _rowTree = Fenwick.build([for (final b in _blocks) b.rows]);
    } else {
      for (final MapEntry(key: b, value: old) in touched.entries) {
        _rowTree.add(b.index, b.rows - old);
      }
    }
    if (!widths || _widestStale) return;
    if (touched.length * _log2(_blocks.length) > _blocks.length) {
      _widestStale = true;
    } else {
      for (final b in touched.keys) {
        _widest.set(b.index, b.widest);
      }
    }
  }

  /// Replaces old lines `s.fromLine ..` with `s.newCount` lines of [after]
  /// from [newFrom]: the blocks they touch are rebuilt with their
  /// untouched lines, and a neighbour when they would fall under 32.
  void _splice(LineSplice s, CodeDocument after, int newFrom) {
    if (s.oldCount == 1 &&
        s.newCount == 1 &&
        _inPlace(s.fromLine, after, newFrom)) {
      return;
    }
    final first = _locate(s.fromLine);
    final last = _locate(s.fromLine + s.oldCount - 1);
    var from = first.block;
    var to = last.block;
    final kept = first.slot + _blocks[to].length - last.slot - 1 + s.newCount;
    var size = kept;
    if (size < blockMin && to - from + 1 < _blocks.length) {
      if (from > 0) {
        from--;
      } else {
        to++;
      }
      size += from < first.block ? _blocks[from].length : _blocks[to].length;
    }
    final head = _blocks[first.block].longs?[first.slot];
    final tail = _blocks[last.block].longs?[last.slot];
    final exact = s.newCount <= 64;
    Iterable<SplicedLine> lines() sync* {
      if (from < first.block) yield* _blocks[from].lines();
      yield* _blocks[first.block].lines(0, first.slot);
      var i = 0;
      for (final e in lineEntries(after, newFrom).take(s.newCount)) {
        final reuse = e is! LongLine
            ? null
            : i == 0
            ? head
            : i == s.newCount - 1
            ? tail
            : null;
        yield freshLine(e, _metrics, _tabSize, exact: exact, reuse: reuse);
        i++;
      }
      yield* _blocks[last.block].lines(last.slot + 1);
      if (to > last.block) yield* _blocks[to].lines();
    }

    final rebuilt = fillBlocks(lines(), blockSizes(size), _metrics);
    final oldRows = [for (var b = from; b <= to; b++) _blocks[b].rows];
    final oldLines = [for (var b = from; b <= to; b++) _blocks[b].length];
    // Same count: the slots are written in place. Otherwise the blocks
    // after them move, a split's or merge's 2B (RW3).
    if (rebuilt.length == to - from + 1) {
      _blocks.setRange(from, to + 1, rebuilt);
      CoreStats.indexWrites += rebuilt.length;
    } else {
      _blocks.replaceRange(from, to + 1, rebuilt);
      CoreStats.indexWrites += _blocks.length - from;
    }
    _lineCount += s.newCount - s.oldCount;
    _totalRows -= oldRows.fold(0, (a, b) => a + b);
    for (final b in rebuilt) {
      _totalRows += b.rows;
    }
    if (rebuilt.length != to - from + 1) {
      _reindex(from);
      _rebuildTrees();
      _widestStale = true;
      return;
    }
    _reindex(from, from + rebuilt.length);
    for (var i = 0; i < rebuilt.length; i++) {
      final b = rebuilt[i];
      _rowTree.add(b.index, b.rows - oldRows[i]);
      _lineTree.add(b.index, b.length - oldLines[i]);
      if (!_widestStale) _widest.set(b.index, b.widest);
    }
  }

  /// An edit inside one line that neither was nor becomes long (K6): its
  /// cells written in its slot and, unless it is a measured wrapped line,
  /// its estimate, with the row tree's path when its rows changed; no
  /// block rebuilt, the widest line left to the layout's measure. False
  /// when it does not apply.
  bool _inPlace(int line, CodeDocument after, int newLine) {
    final (:block, :slot) = _locate(line);
    final b = _blocks[block];
    if (b.longs?[slot] != null || after.isLongLine(newLine)) return false;
    final fresh = freshLine(
      after.lineChunks(newLine).single,
      _metrics,
      _tabSize,
      exact: true,
    );
    if (b.cells[slot] != fresh.cells) {
      b.cells[slot] = fresh.cells;
      CoreStats.indexWrites++;
    }
    // Wrapped, a measured line keeps its rows: the layout lays the edited
    // line out again and writes its rows only when they changed, so a key
    // moves the row tree once at most. Unwrapped (one row a line) the
    // estimate clears the measured bit, so the layout's measure raises
    // the widest line; an estimate's width here would write that tree
    // twice.
    if (_metrics.wrap && b.own[slot] < 0) return true;
    final own = fresh.own | (b.own[slot] & chipBit);
    if (own != b.own[slot]) _setOwn(b, slot, own);
    return true;
  }

  /// Numbers blocks [from] to [to] by position and points their long lines
  /// back at them.
  void _reindex(int from, [int? to]) {
    for (var i = from; i < (to ?? _blocks.length); i++) {
      final b = _blocks[i]..index = i;
      for (final MapEntry(key: slot, value: long) in (b.longs ?? {}).entries) {
        long.onChange = () => _longChanged(b, slot, long);
      }
    }
  }

  /// A long line's chunk was measured: its line takes the new sum.
  void _longChanged(RowBlock b, int slot, LongLineRows long) {
    if (b.index >= _blocks.length || !identical(_blocks[b.index], b)) return;
    _setOwn(b, slot, longOwn(long, b.own[slot]));
    _raise(b, long.width);
  }

  void _rebuildTrees() {
    _rowTree = Fenwick.build([for (final b in _blocks) b.rows]);
    _lineTree = Fenwick.build([for (final b in _blocks) b.length]);
    _lineCount = 0;
    _totalRows = 0;
    for (final b in _blocks) {
      _lineCount += b.length;
      _totalRows += b.rows;
    }
  }

  static int _log2(int x) {
    var bits = 0;
    while ((1 << bits) < x) {
      bits++;
    }
    return bits;
  }
}

/// A walk over a [RowIndex]'s lines from one line, up or down (B.5.1's
/// row walk): each step reads the line's entry in its block and each
/// measure writes it, with no tree search, so a layout reads a few
/// searches whatever the file's size (B-SCROLL-2, B-SCROLL-3). It stays
/// valid through its own measures and long lines' chunk measures, not
/// through any other change to the index.
final class RowCursor {
  new _(this._index, this._block, this._slot, this._line, this._row);

  final RowIndex _index;
  int _block;
  int _slot;
  int _line;
  int _row;

  RowBlock get _b => _index._blocks[_block];

  /// The line.
  int get line => _line;

  /// The line's first row; a hidden line answers the rows above it.
  int get row => _row;

  /// Rows the line shows: 0 when hidden.
  int get displayRows => _b.display[_slot];

  /// The line's wrap rows unfolded.
  int get ownRows => rowsOf(_b.own[_slot]);

  /// Whether the line's rows were measured at the current metrics.
  bool get isMeasured => _b.own[_slot] < 0;

  /// The line's chunk rows when it is long, else null.
  LongLineRows? get longLine => _b.longs?[_slot];

  /// A cursor at the same line, stepping on its own.
  RowCursor copy() => RowCursor._(_index, _block, _slot, _line, _row);

  /// Moves to where [other], a cursor of the same index, stands.
  void moveTo(RowCursor other) {
    _block = other._block;
    _slot = other._slot;
    _line = other._line;
    _row = other._row;
  }

  /// Steps to the next line; false at the last.
  bool next() {
    CoreStats.cursorSteps++;
    if (_line + 1 >= _index.lineCount) return false;
    _row += displayRows;
    _line++;
    if (++_slot == _b.length) {
      _block++;
      _slot = 0;
    }
    return true;
  }

  /// Steps to the line before; false at the first.
  bool previous() {
    CoreStats.cursorSteps++;
    if (_line == 0) return false;
    _line--;
    if (--_slot < 0) {
      _block--;
      _slot = _b.length - 1;
    }
    _row -= displayRows;
    return true;
  }

  /// [RowIndex.setMeasured] for the line: the rows of lines after it
  /// move, its own [row] does not.
  void setMeasured(int rows, {double? widthPx}) =>
      _index._measureAt(_b, _slot, _line, rows, widthPx);

  /// Whether the line's fold chip takes a row of its own (0 or 1).
  int get chipRow => (_b.own[_slot] & chipBit) == 0 ? 0 : 1;

  /// [RowIndex.setChipRow] for the line: the rows of lines after it move,
  /// its own [row] does not.
  void setChipRow(int chipRow) {
    if (chipRow == this.chipRow) return;
    _index.setChipRow(_line, chipRow);
  }
}
