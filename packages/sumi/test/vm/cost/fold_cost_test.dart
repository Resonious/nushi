import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/src/change/line_table.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

import 'fold_fixture.dart';

int _log2(int x) => (log(x + 1) / ln2).ceil();

void main() {
  late SyncExecutor executor;
  setUp(() {
    CoreStats.reset();
    executor = SyncExecutor();
    debugDefaultExecutor = executor;
  });

  // FD6.
  test('fold all is linear in ranges', () {
    final doc = CodeDocument.fromRaw(codeLines(300000));
    final ranges = scanGo(doc);
    expect(ranges.length, greaterThan(30000));
    CoreStats.reset();
    final all = FoldState.empty.foldAll(ranges, doc);
    expect(CoreStats.foldBlocksBuilt, lessThanOrEqualTo(ranges.length));
    expect(all.outermost, isNotEmpty);
  });

  // FD8, K26.
  test('pending folds re-anchor through one hash map', () {
    final m = CodeModel(
      codeLines(300000),
      options: const CodeModelOptions(language: 'go'),
    );
    addTearDown(m.dispose);
    m.scanFolds();
    executor.flush();
    m.foldAll();
    final last = m.doc.lineCount - 1;
    final raw = [
      'changed first line\n',
      for (var l = 1; l < last; l++) '${m.doc.lineText(l)}\n',
      'changed last line',
    ];
    m.applyExternal([(fromLine: 0, toLine: last + 1, rawLines: raw)]);
    CoreStats.reset();
    m.scanFolds();
    executor.flush();
    expect(CoreStats.linesHashed, lessThanOrEqualTo(raw.length + 400));
  });

  // FD9.
  test('mapping folds is local', () {
    final doc = CodeDocument.fromRaw(codeLines(300000));
    final ranges = scanGo(doc);
    final all = FoldState.empty.foldAll(ranges, doc);
    final enter = ChangeSet(const [Change(0, 0, '\n')], doc.length);
    final after = enter.apply(doc);
    CoreStats.reset();
    ranges.map(enter.splices(doc), 1);
    all.map(enter, doc, after, external: false);
    final rf = ranges.length;
    expect(
      CoreStats.foldBlocksMapped,
      lessThanOrEqualTo(2 * (_log2(rf ~/ 64) + 2)),
    );
  });

  // FD9 at two sizes: after Fold all, mapping the folds through a key and
  // asking whether a line is hidden reads the blocks the key touches and
  // a path down the tree, never every block (A.8.1, A.8.4).
  test('mapping folds does not grow with folds', () {
    ({int entries, int mapped}) perKey(int f) {
      var doc = CodeDocument.fromRaw(foldBlocks(f));
      var ranges = scanGo(doc);
      expect(ranges.length, f);
      var folds = FoldState.empty.foldAll(ranges, doc);
      var entries = 0;
      var mapped = 0;
      for (var i = 0; i < 100; i++) {
        // Enter at the top, then a character on the last header's line.
        final last = doc.lineCount - 3;
        final change = i.isEven
            ? const Change(0, 0, '\n')
            : Change(doc.lineEnd(last), doc.lineEnd(last), 'x');
        final set = ChangeSet([change], doc.length);
        final after = set.apply(doc);
        CoreStats.reset();
        ranges = ranges.map(set.splices(doc), i + 1);
        folds = folds.map(set, doc, after, external: false);
        expect(folds.isHidden(after.lineCount - 2), isTrue);
        expect(folds.isHidden(last), isFalse);
        entries = max(entries, CoreStats.foldEntriesTouched);
        mapped = max(mapped, CoreStats.foldBlocksMapped);
        doc = after;
      }
      return (entries: entries, mapped: mapped);
    }

    final small = perKey(1000);
    final big = perKey(100000);
    // Each extra level of blocks may add a node's slots to each of the
    // few paths a key walks or copies.
    final extra = _log2(100000 ~/ 64) - _log2(1000 ~/ 64);
    expect(big.entries - small.entries, lessThanOrEqualTo(64 * extra));
    expect(big.mapped - small.mapped, lessThanOrEqualTo(2 * extra));
  });

  // K23, the S1 part.
  test('side tables after fold all', () {
    final m = CodeModel(
      codeLines(300000),
      options: const CodeModelOptions(language: 'go'),
    );
    addTearDown(m.dispose);
    m.scanFolds();
    executor.flush();
    m.foldAll();
    final table = LineTable<int>(m.doc.lineCount, 0);
    m.registerTable(table);
    // Two tables: the indent columns and the test's, built over the same
    // line count, so they split and merge on the same keys.
    const tables = 2;
    final rf = m.foldRanges.length;
    final mappedPerKey = 2 * (_log2(rf ~/ 64) + 2);
    var splits = 0;
    for (var i = 0; i < 1000; i++) {
      final before = table.debugBlockCount;
      CoreStats.reset();
      m.dispatch(
        m.state.update(
          changes: ChangeSet(const [Change(0, 0, '\n')], m.doc.length),
        ),
      );
      expect(
        CoreStats.foldBlocksMapped,
        lessThanOrEqualTo(mappedPerKey),
        reason: 'key $i',
      );
      // FD6: the outermost spans are not rebuilt for a key that opens no
      // fold (A.8.4: isHidden in O(log F)).
      expect(CoreStats.foldBlocksBuilt, 0, reason: 'key $i');
      expect(table.lineCount, m.doc.lineCount);
      // A.3.2: 3 × 128 + 2b a table, plus 2B on a split or merge.
      final blocks = table.debugBlockCount;
      final b = _log2(blocks);
      final split = blocks != before;
      if (split) splits++;
      expect(
        CoreStats.sideTableWrites,
        lessThanOrEqualTo(
          tables * (3 * 128 + 2 * b + (split ? 2 * blocks : 0)),
        ),
        reason: 'key $i',
      );
    }
    // A split comes at most once per 32 inserted lines (RW3's count).
    expect(splits, lessThanOrEqualTo((1000 / 32).ceil()));
  });
}
