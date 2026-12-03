import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/src/display/row_index.dart';
import 'package:sumi/src/display/wrap_metrics.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _wrap = WrapMetrics(
  wrap: true,
  width: 200,
  narrowAdvance: 10,
  wideAdvance: 17,
);

void main() {
  setUp(CoreStats.reset);

  // RW1.
  test('index equals the naive model', () {
    final r = Random(1);
    var doc = CodeDocument.fromRaw(codeLines(3000));
    final index = RowIndex(doc, _wrap);
    var own = [for (var l = 0; l < doc.lineCount; l++) index.ownRows(l)];
    var chip = List.filled(doc.lineCount, 0);
    var folds = FoldState.empty;
    final widths = <int, double>{};

    // A fold change leaves a chip row only on a folded header (B.8.2,
    // B-FOLD-3): the view sets one on nothing else.
    void dropChips() {
      for (var l = 0; l < chip.length; l++) {
        if (folds.at(l) == null) chip[l] = 0;
      }
    }

    void check(String what) {
      var row = 0;
      for (var l = 0; l < doc.lineCount; l++) {
        final shown = folds.isHidden(l) ? 0 : own[l] + chip[l];
        expect(index.rowOfLine(l), row, reason: '$what: line $l');
        expect(index.displayRows(l), shown, reason: '$what: line $l');
        if (shown > 0) {
          expect(index.lineAtRow(row), (line: l, rowInLine: 0));
          expect(index.lineAtRow(row + shown - 1).line, l);
        }
        row += shown;
      }
      expect(index.totalRows, row, reason: what);
      expect(index.debugShapeError(), isNull, reason: what);
      if (widths.isNotEmpty) {
        expect(
          index.maxLinePx,
          greaterThanOrEqualTo(widths.values.reduce(max)),
        );
      }
    }

    for (var i = 0; i < 10000; i++) {
      final kind = r.nextInt(6);
      final n = doc.lineCount;
      switch (kind) {
        case 0:
          final l = r.nextInt(n);
          final rows = 1 + r.nextInt(4);
          final w = r.nextDouble() * 900;
          index.setMeasured(l, rows, widthPx: w);
          own[l] = rows;
          widths[l] = w;
        case 1 || 2:
          final l = r.nextInt(n);
          final del = min(n - l, r.nextInt(70));
          final add = r.nextInt(70);
          final at = doc.lineStart(l);
          final to = l + del < n ? doc.lineStart(l + del) : doc.length;
          final insert = 'added row\n' * add;
          final set = ChangeSet([Change(at, to, insert)], doc.length);
          final after = set.apply(doc);
          final splices = set.splices(doc);
          final foldsAfter = folds.map(set, doc, after, external: false);
          index
            ..applySplices(splices, after)
            ..applyFolds(folds, foldsAfter);
          doc = after;
          folds = foldsAfter;
          own = _carryOwn(own, splices, doc);
          chip = _mapChips(chip, splices, doc.lineCount);
          dropChips();
          widths.clear();
        case 3:
          final l = r.nextInt(max(1, n - 3));
          final next = folds.fold(
            FoldRange(l, l + 1 + r.nextInt(2), FoldKind.indent),
            doc,
          );
          index.applyFolds(folds, next);
          folds = next;
          dropChips();
        case 4:
          final blocks = folds.blocks.toList();
          if (blocks.isEmpty) continue;
          final next = folds.unfold(blocks[r.nextInt(blocks.length)].header);
          index.applyFolds(folds, next);
          folds = next;
          dropChips();
        default:
          final l = r.nextInt(n);
          final c = folds.at(l) == null ? 0 : r.nextInt(2);
          index.setChipRow(l, c);
          chip[l] = c;
      }
      check('op $i');
    }
  });

  // RW1's splices with wide text and long runs.
  test('splices, measures and chips equal the naive model', () {
    final r = Random(101);
    var doc = CodeDocument.fromRaw(codeLines(1200));
    final index = RowIndex(doc, _wrap);
    var own = [for (var l = 0; l < doc.lineCount; l++) index.ownRows(l)];
    var chip = List.filled(doc.lineCount, 0);
    for (var i = 0; i < 600; i++) {
      final n = doc.lineCount;
      final l = r.nextInt(n);
      switch (r.nextInt(4)) {
        case 0:
          final rows = 1 + r.nextInt(4);
          index.setMeasured(l, rows, widthPx: r.nextDouble() * 900);
          own[l] = rows;
        case 1:
          chip[l] = r.nextInt(2);
          index.setChipRow(l, chip[l]);
        default:
          final del = min(n - l, r.nextInt(r.nextBool() ? 6 : 300));
          final at = doc.lineStart(l);
          final to = l + del < n ? doc.lineStart(l + del) : doc.length;
          final set = ChangeSet([
            Change(at, to, 'これは追加の行です\tx\n' * r.nextInt(150)),
          ], doc.length);
          final after = set.apply(doc);
          final splices = set.splices(doc);
          index.applySplices(splices, after);
          chip = _mapChips(chip, splices, after.lineCount);
          doc = after;
          own = _carryOwn(own, splices, doc);
      }
      var row = 0;
      for (var x = 0; x < doc.lineCount; x++) {
        final shown = own[x] + chip[x];
        expect(index.rowOfLine(x), row, reason: 'op $i line $x');
        expect(index.lineAtRow(row + shown - 1), (
          line: x,
          rowInLine: shown - 1,
        ));
        row += shown;
      }
      expect(index.totalRows, row, reason: 'op $i');
      expect(index.lineCount, doc.lineCount, reason: 'op $i');
      expect(index.debugShapeError(), isNull, reason: 'op $i');
    }
  });

  // RW7.
  test('rows are 32-bit', () {
    final doc = CodeDocument.fromRaw(oneLine(5 << 20));
    final index = RowIndex(
      doc,
      const WrapMetrics(
        wrap: true,
        width: 200,
        narrowAdvance: 10,
        wideAdvance: 17,
        slack: 0,
      ),
    );
    final long = index.longLine(0)!;
    final rows = index.ownRows(0);
    expect(rows, greaterThan(65535));
    expect(long.rowOfChunk(0), 0);
    for (var c = 1; c < long.chunkCount; c++) {
      expect(long.rowOfChunk(c), greaterThan(long.rowOfChunk(c - 1)));
    }
    final last = long.chunkAtRow(rows - 1);
    expect(last.chunk, long.chunkCount - 1);
    expect(long.rowOfChunk(last.chunk) + last.rowInChunk, rows - 1);
    expect(index.totalRows, rows);
  });

  // B.2.4, B.2.6: unwrapped, a long line's chunks sit side by side on one
  // row, through measures, a resize and an edit.
  test('an unwrapped long line is one row', () {
    const flat = WrapMetrics(
      wrap: false,
      width: 200,
      narrowAdvance: 10,
      wideAdvance: 17,
    );
    final doc = CodeDocument.fromRaw('${oneLine(20000)}\nshort');
    final index = RowIndex(doc, flat);
    final long = index.longLine(0)!;
    expect(long.chunkCount, greaterThan(4));
    expect(index.ownRows(0), 1);
    expect(index.totalRows, 2);
    for (var c = 0; c < long.chunkCount; c++) {
      expect(long.rowOfChunk(c), c == 0 ? 0 : 1);
    }
    expect(long.chunkAtRow(0).chunk, 0);
    long.setMeasured(2, 1, widthPx: 123);
    expect(long.chunkMeasured(2), isTrue);
    expect(long.chunkWidth(2), 123);
    expect(long.chunkRows(2), 0);
    expect(index.totalRows, 2);
    index.setMetrics(_wrap);
    expect(index.ownRows(0), greaterThan(long.chunkCount));
    expect(long.chunkMeasured(2), isFalse);
    index.setMetrics(flat);
    expect(index.ownRows(0), 1);
    final cut = ChangeSet(const [Change(0, 3000, '')], doc.length);
    index.applySplices(cut.splices(doc), cut.apply(doc));
    expect(index.ownRows(0), 1);
    expect(index.totalRows, 2);
  });

  // RW8: the formula alone, no accuracy claim.
  test('estimate is the formula', () {
    expect(_wrap.estimate(10, 0), 1);
    expect(_wrap.estimate(20, 0), 1);
    expect(_wrap.estimate(21, 0), 2);
    expect(_wrap.estimate(40, 0), 3);
    expect(_wrap.estimate(0, 12), 2);
    expect(_wrap.estimate(4, 8), 1);
    expect(_wrap.estimate(5, 9), 2);
    expect(WrapMetrics.unmeasured.estimate(100000, 5000), 1);
  });

  // RW11.
  test('widest line is a tree root', () {
    final doc = CodeDocument.fromRaw(codeLines(5000));
    final index = RowIndex(doc, _wrap);
    final r = Random(11);
    var widest = 0.0;
    for (var i = 0; i < 2000; i++) {
      final w = r.nextDouble() * 5000;
      CoreStats.reset();
      index.setMeasured(r.nextInt(5000), 1, widthPx: w);
      widest = max(widest, w);
      expect(index.maxLinePx, greaterThanOrEqualTo(widest));
      final blocks = index.debugBlockCount;
      expect(
        CoreStats.indexWrites,
        lessThanOrEqualTo(
          1 +
              2 * (log(blocks + 1) / ln2).ceil() +
              (log(blocks) / ln2).ceil() +
              1,
        ),
      );
    }
  });

  // The view's row walk: a cursor answers what the index does, measures
  // through it as setMeasured does, and steps with no tree search.
  test('a cursor walks lines without searching', () {
    final r = Random(13);
    final doc = CodeDocument.fromRaw(codeLines(5000));
    final index = RowIndex(doc, _wrap);
    var folds = FoldState.empty;
    for (var h = 40; h < 4900; h += 97) {
      folds = folds.fold(FoldRange(h, h + 30, FoldKind.indent), doc);
    }
    index.applyFolds(FoldState.empty, folds);
    for (var i = 0; i < 40; i++) {
      final from = r.nextInt(doc.lineCount);
      CoreStats.reset();
      final c = index.cursorAtLine(from);
      final blocks = index.debugBlockCount;
      final search = 2 * (log(blocks + 1) / ln2).ceil() + 1;
      expect(CoreStats.indexReads, lessThanOrEqualTo(search));
      final down = r.nextBool();
      for (var step = 0; step < 300; step++) {
        if (c.displayRows > 0 && r.nextInt(3) == 0) {
          c.setMeasured(1 + r.nextInt(3), widthPx: r.nextDouble() * 900);
        }
        if (!(down ? c.next() : c.previous())) break;
      }
      expect(CoreStats.indexReads, lessThanOrEqualTo(search));
      expect(c.row, index.rowOfLine(c.line), reason: 'walk $i');
      expect(c.displayRows, index.displayRows(c.line));
      expect(c.ownRows, index.ownRows(c.line));
      expect(c.isMeasured, index.isMeasured(c.line));
      expect(index.debugShapeError(), isNull);
      final row = r.nextInt(index.totalRows);
      final at = index.cursorAtRow(row);
      final want = index.lineAtRow(row);
      expect((at.cursor.line, at.rowInLine), (want.line, want.rowInLine));
      expect(at.cursor.row, row - want.rowInLine);
    }
  });

  // RW12.
  test('tab cells compose across chunks', () {
    final r = Random(12);
    for (final tabSize in [2, 4, 8]) {
      final b = StringBuffer();
      while (b.length < 30000) {
        b.write(['ab', '\t', '漢字', 'x\ty', ' '][r.nextInt(5)]);
      }
      final line = b.toString();
      // Exact cells come from the UI's own scan of a small splice.
      final empty = CodeDocument.fromRaw('');
      final open = ChangeSet([Change(0, 0, line)], 0);
      final doc = open.apply(empty);
      final index = RowIndex(empty, _wrap, tabSize: tabSize)
        ..applySplices(open.splices(empty), doc);
      final long = index.longLine(0)!;
      final chunks = doc.lineChunks(0);
      var cells = 0;
      for (var c = 0; c < chunks.length; c++) {
        expect(long.startCellsOf(c), cells, reason: 'tab $tabSize chunk $c');
        cells = LineDisplay.of(
          chunks[c],
          tabSize: tabSize,
          startCells: cells,
        ).endCells;
      }
      final at = doc.lineStart(0) + 15000;
      final edited = doc.replace(at, at, '\t', const []);
      CoreStats.reset();
      index.applySplices(
        ChangeSet([Change(at, at, '\t')], doc.length).splices(doc),
        edited,
      );
      expect(CoreStats.cellScanUnits, lessThanOrEqualTo(4096));
    }
  });
}

/// [own] rows through [splices] without the index: a line no splice
/// touched keeps its rows, measured or not; a splice's new lines take the
/// estimate from their cells (exact for a splice of at most 64 new lines,
/// line lengths above, A-D10).
List<int> _carryOwn(List<int> own, LineSplices splices, CodeDocument after) {
  final out = List.filled(after.lineCount, 0);
  for (var x = 0; x < own.length; x++) {
    final to = splices.mapLine(x);
    if (to >= 0) out[to] = own[x];
  }
  var delta = 0;
  for (final s in splices.list) {
    final start = s.fromLine + delta;
    for (var x = start; x < start + s.newCount; x++) {
      final text = after.lineText(x);
      if (s.newCount <= 64) {
        final d = LineDisplay.of(text, tabSize: 4);
        out[x] = _wrap.estimate(d.narrowCells, d.wideClusters);
      } else {
        out[x] = _wrap.estimate(text.length, 0);
      }
    }
    delta += s.newCount - s.oldCount;
  }
  return out;
}

/// [chips] of the old lines carried to their new lines through [splices];
/// lines a splice replaced start without one.
List<int> _mapChips(List<int> chips, LineSplices splices, int lineCount) {
  final out = List.filled(lineCount, 0);
  for (var x = 0; x < chips.length; x++) {
    final to = splices.mapLine(x);
    if (to >= 0) out[to] = chips[x];
  }
  return out;
}
