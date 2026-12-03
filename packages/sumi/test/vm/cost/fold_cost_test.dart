import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/src/change/line_table.dart';
import 'package:sumi/src/fold/scan.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _lane = 'lane (i)';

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
  test('fold all is linear in ranges', skip: _lane, () {
    final doc = CodeDocument.fromRaw(codeLines(300000));
    final ranges = _scan(doc);
    expect(ranges.length, greaterThan(30000));
    CoreStats.reset();
    final all = FoldState.empty.foldAll(ranges, doc);
    expect(CoreStats.foldBlocksBuilt, lessThanOrEqualTo(ranges.length));
    expect(all.outermost, isNotEmpty);
  });

  // FD8, K26.
  test('pending folds re-anchor through one hash map', skip: _lane, () {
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
  test('mapping folds is local', skip: _lane, () {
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
  test('side tables after fold all', skip: _lane, () {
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
    final b = _log2(m.doc.lineCount ~/ 32);
    for (var i = 0; i < 1000; i++) {
      m.dispatch(
        m.state.update(
          changes: ChangeSet(const [Change(0, 0, '\n')], m.doc.length),
        ),
      );
      final perTable = 3 * 128 + 2 * b + 2 * (m.doc.lineCount ~/ 32);
      expect(CoreStats.sideTableWrites, lessThanOrEqualTo(2 * perTable));
      expect(table.lineCount, m.doc.lineCount);
      CoreStats.reset();
    }
  });
}
