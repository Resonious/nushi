import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/src/change/line_table.dart';
import 'package:sumi/src/fold/scan.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

int _log2(int x) => (log(x + 1) / ln2).ceil();

FoldRanges _scan(CodeDocument doc) {
  final s = FoldScan(doc, LanguageProfile.forLanguage('go'), tabSize: 4).run();
  return FoldRanges.fromArrays(0, s.headers, s.lastHidden, s.kinds);
}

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
    final ranges = _scan(doc);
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
    final ranges = _scan(doc);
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
    // Two tables: the indent columns and the test's. B is at most one
    // block per 32 lines; a split or merge happens at most once per 32
    // inserted lines (RW3's count).
    const tables = 2;
    const keys = 1000;
    final blocks = (m.doc.lineCount + keys) ~/ 32 + 1;
    final b = _log2(blocks);
    final rf = m.foldRanges.length;
    final mappedPerKey = 2 * (_log2(rf ~/ 64) + 2);
    CoreStats.reset();
    var writes = 0;
    for (var i = 0; i < keys; i++) {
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
      writes += CoreStats.sideTableWrites;
      CoreStats.reset();
    }
    final perTable = keys * (3 * 128 + 2 * b) + (keys / 32).ceil() * 2 * blocks;
    expect(writes, lessThanOrEqualTo(tables * perTable));
  });
}
