// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:typed_data';

import 'package:sumi/src/display/cell_run.dart';
import 'package:sumi/src/display/fenwick.dart';
import 'package:sumi/src/display/wrap_metrics.dart';
import 'package:sumi/src/stats.dart';

/// Rows of one long line's chunks (A.9): chunk cells and chunk rows with a
/// Fenwick tree over chunks; the line's `own` rows are the chunk sum. Each
/// chunk keeps its cells as a function of where it starts ([CellRun]), and
/// the runs compose in a segment tree, so the startCells of any chunk is
/// O(log chunks) and an edit rescans only its own chunk. Internal.
final class LongLineRows {
  /// The rows of [chunks] (the document's own) with their [runs], every
  /// chunk estimated at [metrics].
  factory(
    List<String> chunks,
    List<CellRun> runs,
    WrapMetrics metrics,
    int tabSize,
  ) {
    return LongLineRows._(
        chunks,
        runs,
        Int32List(chunks.length),
        Float64List(chunks.length),
        metrics,
        tabSize,
      )
      .._estimateFrom(0, chunks.length, 0)
      .._index();
  }

  /// [chunks] with cells counted exactly when [exact], else from their
  /// lengths (a large splice: the worker's cells follow).
  factory of(
    List<String> chunks,
    WrapMetrics metrics,
    int tabSize, {
    required bool exact,
  }) => LongLineRows(
    chunks,
    [for (final c in chunks) _runOf(c, tabSize, exact: exact)],
    metrics,
    tabSize,
  );

  new _(
    this._chunks,
    this._runs,
    this._rows,
    this._px,
    this._metrics,
    this._tabSize,
  );

  static const int _measuredBit = 0x80000000;
  static const int _rowsMask = 0x7FFFFFFF;

  final List<String> _chunks;
  final List<CellRun> _runs;

  /// Each chunk's rows, top bit set when measured.
  final Int32List _rows;

  /// Each chunk's width in pixels unwrapped: estimated, or measured.
  final Float64List _px;

  WrapMetrics _metrics;
  int _tabSize;
  Fenwick _rowTree = Fenwick.build(const []);
  WidthTree _pxTree = WidthTree.build(const []);
  List<CellRun> _runTree = const [];
  int _runLeaves = 1;
  int _total = 0;
  int _measured = 0;
  double _width = 0;

  /// Called after [setMeasured] changed this line's rows or width, so the
  /// row index can update the line's entry. Set by the index.
  void Function()? onChange;

  /// Chunks of the line, the document's own.
  int get chunkCount => _chunks.length;

  /// The line's rows: the chunk sum.
  int get rows => _total;

  /// The line's width in pixels unwrapped.
  double get width => _width;

  /// Whether every chunk was measured at the current metrics.
  bool get measured => _measured == _chunks.length;

  /// First row of [chunk] within the line.
  int rowOfChunk(int chunk) {
    RangeError.checkValidIndex(chunk, _chunks, 'chunk');
    return _rowTree.prefix(chunk);
  }

  /// The chunk showing [rowInLine] and the row within it.
  ({int chunk, int rowInChunk}) chunkAtRow(int rowInLine) {
    RangeError.checkValueInInterval(rowInLine, 0, _total - 1, 'rowInLine');
    final at = _rowTree.find(rowInLine);
    return (chunk: at.index, rowInChunk: at.offset);
  }

  /// Rows [chunk] takes: its estimate or measured rows wrapped; unwrapped
  /// the line is one row, held by chunk 0 (B.2.4, B.2.6).
  int chunkRows(int chunk) => _rows[chunk] & _rowsMask;

  /// Whether [chunk] was measured at the current metrics.
  bool chunkMeasured(int chunk) => _rows[chunk] < 0;

  /// [chunk]'s width in pixels unwrapped: estimated, or measured.
  /// Counted in indexReads.
  double chunkWidth(int chunk) {
    CoreStats.indexReads++;
    return _px[chunk];
  }

  /// The x of [chunk]'s left edge from the line's column 0 unwrapped: the
  /// widths of the chunks before it. O(log chunks), counted in indexReads.
  double chunkLeft(int chunk) {
    RangeError.checkValueInInterval(chunk, 0, _chunks.length, 'chunk');
    return _pxTree.prefix(chunk);
  }

  /// The chunk under [x] unwrapped: the first whose right edge passes it,
  /// chunk 0 before the line and the last chunk past its end. O(log
  /// chunks), counted in indexReads.
  int chunkAtX(double x) => x < 0 ? 0 : _pxTree.find(x);

  /// Records [chunk]'s laid-out rows, and its width when unwrapped.
  /// Unwrapped, chunks sit side by side on one row, so [rows] (1) is not
  /// summed: the line keeps one row.
  void setMeasured(int chunk, int rows, {double? widthPx}) {
    RangeError.checkValidIndex(chunk, _chunks, 'chunk');
    RangeError.checkValueInInterval(rows, 1, _rowsMask, 'rows');
    final kept = _metrics.wrap ? rows : _unwrappedRows(chunk);
    final old = _rows[chunk];
    if (old >= 0) _measured++;
    _rows[chunk] = kept | _measuredBit;
    CoreStats.indexWrites++;
    final delta = kept - (old & _rowsMask);
    _rowTree.add(chunk, delta);
    _total += delta;
    if (widthPx != null) {
      _width += widthPx - _px[chunk];
      _pxTree.add(chunk, widthPx - _px[chunk]);
      _px[chunk] = widthPx;
      CoreStats.indexWrites++;
    }
    onChange?.call();
  }

  /// The display cells before [chunk], counted from the line's start
  /// (RW12).
  int startCellsOf(int chunk) {
    RangeError.checkValueInInterval(chunk, 0, _chunks.length, 'chunk');
    return _prefixRun(chunk).endCells(0, _tabSize);
  }

  /// The line after an edit to [chunks]: chunks identical to this line's
  /// at either end keep their cells, rows and measurements; the rest are
  /// counted again (exactly when [exact]) and estimated, as is the first
  /// tabbed chunk after them, whose tab may now start elsewhere.
  LongLineRows edited(List<String> chunks, {required bool exact}) {
    final most = chunks.length < _chunks.length
        ? chunks.length
        : _chunks.length;
    var head = 0;
    while (head < most && identical(chunks[head], _chunks[head])) {
      head++;
    }
    var tail = 0;
    while (head + tail < most &&
        identical(
          chunks[chunks.length - 1 - tail],
          _chunks[_chunks.length - 1 - tail],
        )) {
      tail++;
    }
    final n = chunks.length;
    final kept = _chunks.length - tail;
    final runs = [
      ..._runs.take(head),
      for (var i = head; i < n - tail; i++)
        _runOf(chunks[i], _tabSize, exact: exact),
      ..._runs.skip(kept),
    ];
    final rows = Int32List(n)
      ..setRange(0, head, _rows)
      ..setRange(n - tail, n, _rows, kept);
    final px = Float64List(n)
      ..setRange(0, head, _px)
      ..setRange(n - tail, n, _px, kept);
    CoreStats.indexWrites += 2 * (head + tail);
    final next = LongLineRows._(chunks, runs, rows, px, _metrics, _tabSize);
    var start = _prefixRun(head).endCells(0, _tabSize);
    start = next._estimateFrom(head, n - tail, start);
    for (var i = n - tail; i < n; i++) {
      if (runs[i].tabbed) {
        if (rows[i] >= 0) next._estimateFrom(i, i + 1, start);
        break;
      }
      start = runs[i].endCells(start, _tabSize);
    }
    return next.._index();
  }

  /// Takes the worker's packed runs ([CellRun.packChunks]); unmeasured
  /// chunks are estimated again. Ignored when the chunk count differs.
  void setRuns(Uint32List packed) {
    if (packed.length != 2 * _chunks.length) return;
    for (var i = 0; i < _chunks.length; i++) {
      _runs[i] = CellRun.unpack(packed, i);
    }
    _reestimate(keepMeasured: true);
  }

  /// New metrics: every chunk estimated again, measurements cleared.
  void setMetrics(WrapMetrics metrics) {
    _metrics = metrics;
    _reestimate(keepMeasured: false);
  }

  /// A new tab size; the runs follow from the worker's next cells.
  void setTabSize(int tabSize) {
    _tabSize = tabSize;
    _index();
  }

  static CellRun _runOf(String chunk, int tabSize, {required bool exact}) =>
      exact ? CellRun.scan(chunk, tabSize) : CellRun.plain(chunk.length);

  void _reestimate({required bool keepMeasured}) {
    var start = 0;
    for (var i = 0; i < _chunks.length; i++) {
      if (!keepMeasured || _rows[i] >= 0) _estimateFrom(i, i + 1, start);
      start = _runs[i].endCells(start, _tabSize);
    }
    _index();
  }

  /// Estimates chunks [from] to [to] (exclusive), the first starting at
  /// [start] cells; answers the cells at [to].
  int _estimateFrom(int from, int to, int start) {
    var at = start;
    for (var i = from; i < to; i++) {
      final run = _runs[i];
      final narrow = run.narrowFrom(at, _tabSize);
      _rows[i] = _metrics.estimate(narrow, run.wide);
      _px[i] =
          narrow * _metrics.narrowAdvance + run.wide * _metrics.wideAdvance;
      at = run.endCells(at, _tabSize);
    }
    CoreStats.rowsEstimated += to - from;
    CoreStats.indexWrites += 2 * (to - from);
    return at;
  }

  /// A chunk's rows unwrapped: the line's one row sits on chunk 0.
  static int _unwrappedRows(int chunk) => chunk == 0 ? 1 : 0;

  /// Rebuilds the totals, the row tree and the run tree.
  void _index() {
    final n = _chunks.length;
    if (!_metrics.wrap) {
      for (var i = 0; i < n; i++) {
        _rows[i] = _unwrappedRows(i) | (_rows[i] < 0 ? _measuredBit : 0);
      }
    }
    _total = 0;
    _measured = 0;
    _width = 0;
    final rows = List<int>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      rows[i] = _rows[i] & _rowsMask;
      _total += rows[i];
      if (_rows[i] < 0) _measured++;
      _width += _px[i];
    }
    _rowTree = Fenwick.build(rows);
    _pxTree = WidthTree.build(_px);
    var leaves = 1;
    while (leaves < n) {
      leaves *= 2;
    }
    const none = CellRun.plain(0);
    final tree = List<CellRun>.filled(2 * leaves, none)
      ..setRange(leaves, leaves + n, _runs);
    for (var i = leaves - 1; i > 0; i--) {
      tree[i] = tree[2 * i].then(tree[2 * i + 1], _tabSize);
    }
    _runTree = tree;
    _runLeaves = leaves;
  }

  /// The runs of chunks before [chunk] composed. O(log chunks).
  CellRun _prefixRun(int chunk) {
    const none = CellRun.plain(0);
    var acc = none;
    final right = <CellRun>[];
    var lo = _runLeaves;
    var hi = _runLeaves + chunk;
    while (lo < hi) {
      if (lo.isOdd) acc = acc.then(_runTree[lo++], _tabSize);
      if (hi.isOdd) right.add(_runTree[--hi]);
      lo >>= 1;
      hi >>= 1;
    }
    for (final run in right.reversed) {
      acc = acc.then(run, _tabSize);
    }
    return acc;
  }
}
