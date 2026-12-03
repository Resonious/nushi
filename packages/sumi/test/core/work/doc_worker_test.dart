import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/src/fold/scan.dart';
import 'package:sumi/src/work/doc_worker.dart';
import 'package:sumi/src/work/messages.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _lane = 'lane (i)';

/// A stand-in highlighter: every line one span of style 1.
final class _OneSpan implements SyntaxEngine {
  @override
  LineTokenizer? get lineTokenizer => null;

  @override
  int? get wholePassLimit => null;

  @override
  List<LineSpans?> highlightLines(List<String> lines) => [
    for (final l in lines) LineSpans.fromList([0, l.length, 1]),
  ];
}

SyntaxEngine _engine(String language) => _OneSpan();

void main() {
  late SyncExecutor executor;
  setUp(() {
    CoreStats.reset();
    executor = SyncExecutor();
    debugDefaultExecutor = executor;
  });

  // EX5.
  test("the worker's copy stays in step", skip: _lane, () {
    final r = Random(5);
    final raw = codeLines(500);
    var doc = CodeDocument.fromRaw(raw);
    final worker = DocWorker()
      ..receive(DocInit(0, raw, const DocSettings(language: 'go')));
    for (var v = 1; v <= 1000; v++) {
      final text = doc.text;
      final a = resolveOffset(text, r.nextInt(1 << 20));
      final b = min(doc.length, a + r.nextInt(5));
      final set = ChangeSet([
        Change(a, b, ['x', '\n', '', '日'][r.nextInt(4)]),
      ], doc.length);
      doc = set.apply(doc);
      worker.receive(DocChange(v, set));
      if (v % 50 == 0) {
        while (worker.step(1 << 16, (_) {})) {}
      }
    }
    expect(worker.debugDoc.sameText(doc), isTrue);
  });

  // EX6.
  test('stale results map or drop', skip: _lane, () {
    final m = CodeModel(
      codeLines(400),
      options: const CodeModelOptions(language: 'go'),
    );
    addTearDown(m.dispose);
    m.scanFolds();
    executor.runOne();
    for (var i = 0; i < 3; i++) {
      m.run((s) => insertText(s, 'line $i\n'));
    }
    executor.flush();
    final fresh = FoldScan(
      m.doc,
      LanguageProfile.forLanguage('go'),
      tabSize: 4,
    ).run();
    final touched = m
        .changesSince(0)!
        .splices(CodeDocument.fromRaw(codeLines(400)));
    for (var i = 0; i < fresh.headers.length; i++) {
      final h = fresh.headers[i];
      if (h < touched.firstLine + 4) continue;
      expect(m.foldRanges.startingAt(h)?.lastHidden, fresh.lastHidden[i]);
    }

    final big = CodeModel(
      [for (var i = 0; i < 400; i++) 'a\tb\t日本'].join('\n'),
      options: const CodeModelOptions(tabSize: 8),
    );
    addTearDown(big.dispose);
    big.run((s) => insertText(s, 'x\tz\n' * 100));
    executor.runOne();
    final mid = big.doc.lineStart(200);
    big.dispatch(
      big.state.update(
        changes: ChangeSet([Change(mid, mid, '\t')], big.doc.length),
      ),
    );
    final rowsBefore = big.rows.ownRows(200);
    executor.flush();
    expect(big.rows.ownRows(200), rowsBefore);
  });

  // EX7.
  test('syntax set later needs no new text', skip: _lane, () {
    final worker = DocWorker();
    final posted = <Object>[];
    worker
      ..receive(DocInit(0, codeLines(50), const DocSettings(language: 'go')))
      ..receive(
        const DocSettingsChange(DocSettings(language: 'go', syntax: _engine)),
      )
      ..receive(const DocHint(0, 49));
    while (worker.step(1 << 16, posted.add)) {}
    expect(posted.whereType<SpansResult>(), isNotEmpty);
    expect(CoreStats.engineBuilds, 1);

    final m = CodeModel(
      codeLines(50),
      options: const CodeModelOptions(language: 'go'),
    );
    addTearDown(m.dispose);
    executor.flush();
    expect(CoreStats.workerFullTexts, 1);
  });

  // EX9.
  test('results never land mid-dispatch', skip: _lane, () {
    final m = CodeModel(
      codeLines(200),
      options: const CodeModelOptions(language: 'go'),
    );
    addTearDown(m.dispose);
    m.scanFolds();
    final seen = <int>[];
    m.addListener((u) {
      seen.add(u.version);
      expect(executor.runOne, returnsNormally);
    });
    final v = m.version;
    m
      ..run((s) => insertText(s, 'func a() {\n}\n'))
      ..run((s) => insertText(s, 'x'));
    expect(m.version, v + 2);
    executor.flush();
    expect(m.foldRanges.version, m.version);
    expect(seen.first, v + 1);
  });
}
