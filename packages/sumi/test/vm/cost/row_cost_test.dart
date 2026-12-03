import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/src/display/row_index.dart';
import 'package:sumi/src/display/wrap_metrics.dart';
import 'package:sumi/src/fold/scan.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _wrap = WrapMetrics(
  wrap: true,
  width: 800,
  narrowAdvance: 8,
  wideAdvance: 14,
);

int _log2(int x) => (log(x + 1) / ln2).ceil();

void main() {
  setUp(CoreStats.reset);

  // RW2.
  test('one measured line is log blocks', () {
    final doc = CodeDocument.fromRaw(codeLines(300000));
    final index = RowIndex(doc, _wrap);
    final b = _log2(index.debugBlockCount);
    for (final line in [0, 150000, 299999]) {
      CoreStats.reset();
      index.setMeasured(line, 3);
      expect(CoreStats.indexWrites, lessThanOrEqualTo(1 + 2 * b));
    }
  });

  // K6's index part: a key inside one line writes its slot and, when its
  // rows change, a path of the row tree; no block is rebuilt.
  test('an edit inside a line writes in place', () {
    var doc = CodeDocument.fromRaw(codeLines(300000));
    final index = RowIndex(doc, _wrap);
    final b = _log2(index.debugBlockCount);
    for (final line in [0, 150000, 299999]) {
      for (var i = 0; i < 200; i++) {
        final at = doc.lineEnd(line);
        final set = ChangeSet([Change(at, at, 'w')], doc.length);
        final after = set.apply(doc);
        CoreStats.reset();
        index.applySplices(set.splices(doc), after);
        expect(CoreStats.indexWrites, lessThanOrEqualTo(1 + 2 * b));
        doc = after;
      }
      final fresh = RowIndex(doc, _wrap);
      expect(index.rowOfLine(line), fresh.rowOfLine(line));
      expect(index.displayRows(line), fresh.displayRows(line));
      expect(index.totalRows, fresh.totalRows);
    }
  });

  // RW3.
  test('Enter at the top is local', () {
    var doc = CodeDocument.fromRaw(codeLines(300000));
    final index = RowIndex(doc, _wrap);
    final blocks = index.debugBlockCount;
    final b = _log2(blocks);
    CoreStats.reset();
    for (var i = 0; i < 1000; i++) {
      final set = ChangeSet(const [Change(0, 0, '\n')], doc.length);
      final after = set.apply(doc);
      index.applySplices(set.splices(doc), after);
      doc = after;
    }
    expect(
      CoreStats.indexWrites,
      lessThanOrEqualTo(
        1000 * (3 * 128 + 2 * b) + (1000 / 32).ceil() * (2 * blocks + 384),
      ),
    );
  });

  // RW3 at two sizes: a key that splits no block writes the blocks it
  // touches and a path of each tree, never the list of every block.
  test('Enter at the top does not grow with the file', () {
    int perKey(int lines) {
      var doc = CodeDocument.fromRaw(codeLines(lines));
      final index = RowIndex(doc, _wrap);
      var most = 0;
      for (var i = 0; i < 200; i++) {
        final set = ChangeSet(const [Change(0, 0, '\n')], doc.length);
        final after = set.apply(doc);
        final blocks = index.debugBlockCount;
        CoreStats.reset();
        index.applySplices(set.splices(doc), after);
        if (index.debugBlockCount == blocks) {
          most = max(most, CoreStats.indexWrites);
        }
        doc = after;
      }
      return most;
    }

    final extraB = _log2(300000 ~/ 32) - _log2(3000 ~/ 64);
    expect(perKey(300000) - perKey(3000), lessThanOrEqualTo(2 * extraB));
  });

  // RW4.
  test('a resize re-estimates once', () {
    final doc = CodeDocument.fromRaw(codeLines(300000));
    final index = RowIndex(doc, _wrap);
    CoreStats.reset();
    index.setMetrics(
      const WrapMetrics(
        wrap: true,
        width: 320,
        narrowAdvance: 8,
        wideAdvance: 14,
      ),
    );
    expect(CoreStats.rowsEstimated, 300000);
    expect(
      CoreStats.indexWrites,
      lessThanOrEqualTo(2 * 300000 + 2 * index.debugBlockCount),
    );
  });

  // RW5.
  test('fold all writes each hidden line once', () {
    final doc = CodeDocument.fromRaw(codeLines(300000));
    final index = RowIndex(doc, _wrap);
    final scan = FoldRangesFixture.of(doc);
    final all = FoldState.empty.foldAll(scan, doc);
    var hidden = 0;
    for (final span in all.outermost) {
      hidden += span.lastHidden - span.header;
    }
    final headers = all.blocks.length;
    final blocks = index.debugBlockCount;
    CoreStats.reset();
    index.applyFolds(FoldState.empty, all);
    expect(
      CoreStats.indexWrites,
      lessThanOrEqualTo(hidden + headers + 2 * blocks),
    );
    CoreStats.reset();
    index.applyFolds(all, FoldState.empty);
    expect(
      CoreStats.indexWrites,
      lessThanOrEqualTo(hidden + headers + 2 * blocks),
    );
    final one = FoldState.empty.fold(scan[0], doc);
    CoreStats.reset();
    index.applyFolds(FoldState.empty, one);
    expect(
      CoreStats.indexWrites,
      lessThanOrEqualTo(scan[0].hiddenCount + 2 * blocks),
    );
    var total = 0;
    for (var l = 0; l < doc.lineCount; l++) {
      total += index.displayRows(l);
    }
    expect(index.totalRows, total);
  });

  // RW6.
  test('a half-file merge is linear in the lines it replaces', () {
    final doc = CodeDocument.fromRaw(codeLines(300000));
    final index = RowIndex(doc, _wrap);
    final from = doc.lineStart(75000);
    final to = doc.lineStart(225000);
    final set = ChangeSet([
      Change(from, to, 'merged line\n' * 150000),
    ], doc.length);
    final after = set.apply(doc);
    CoreStats.reset();
    index.applySplices(set.splices(doc), after);
    expect(
      CoreStats.indexWrites,
      lessThanOrEqualTo(3 * (150000 + 256) + 2 * index.debugBlockCount),
    );
  });

  // RW9.
  test('per-frame index work does not grow with the file', () {
    (int, int) frames(int lines) {
      final index = RowIndex(CodeDocument.fromRaw(codeLines(lines)), _wrap);
      CoreStats.reset();
      for (var frame = 0; frame < 50; frame++) {
        final top = index.lineAtRow(frame * 60).line;
        for (var l = top; l < top + 81; l++) {
          index.setMeasured(l, 1 + l % 2);
        }
      }
      return (CoreStats.indexWrites, CoreStats.indexReads);
    }

    final small = frames(3000);
    final big = frames(300000);
    final extraB = _log2(300000 ~/ 32) - _log2(3000 ~/ 64);
    const ops = 50 * 82;
    expect(big.$1 - small.$1, lessThanOrEqualTo(ops * 2 * extraB));
    expect(big.$2 - small.$2, lessThanOrEqualTo(ops * 2 * extraB));
  });

  // RW10.
  test('twelve bytes a line', () {
    final index = RowIndex(CodeDocument.fromRaw(codeLines(300000)), _wrap);
    // Twelve bytes a line, plus at most one block's spare room.
    expect(index.debugLineBytes, greaterThanOrEqualTo(12 * 300000));
    expect(index.debugLineBytes, lessThanOrEqualTo(12 * (300000 + 128)));
  });
}

/// The fold ranges of a generated file, scanned once.
abstract final class FoldRangesFixture {
  static FoldRanges of(CodeDocument doc) {
    final scan = FoldScan(doc, LanguageProfile.generic, tabSize: 4).run();
    return FoldRanges.fromArrays(0, scan.headers, scan.lastHidden, scan.kinds);
  }
}
