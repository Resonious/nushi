import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/src/display/wrap_metrics.dart';
import 'package:sumi/src/fold/scan.dart';
import 'package:sumi/src/work/doc_worker.dart';
import 'package:sumi/src/work/messages.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// A stand-in highlighter: every line one span of style 1.
final class _OneSpan implements SyntaxEngine {
  const new([this.wholePassLimit]);

  @override
  LineTokenizer? get lineTokenizer => null;

  @override
  final int? wholePassLimit;

  @override
  List<LineSpans?> highlightLines(List<String> lines) => [
    for (final l in lines) LineSpans.fromList([0, l.length, 1]),
  ];
}

SyntaxEngine _engine(String language) => const _OneSpan();

/// Whether this runs on the web, where no whole pass runs (B.7.2).
const bool _web = bool.fromEnvironment('dart.library.js_interop');

/// Whole passes only up to 100 units.
SyntaxEngine _limited(String language) => const _OneSpan(100);

void main() {
  late SyncExecutor executor;
  setUp(() {
    CoreStats.reset();
    executor = SyncExecutor();
    debugDefaultExecutor = executor;
  });

  // EX5.
  test("the worker's copy stays in step", () {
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
  test('stale results map or drop', () {
    // Big enough that the scan takes several steps, so edits land while
    // it runs and its result is for an older version.
    final raw = codeLines(8000);
    final m = CodeModel(raw, options: const CodeModelOptions(language: 'go'));
    addTearDown(m.dispose);
    while (CoreStats.foldScanUnits == 0) {
      expect(executor.runOne(), isTrue);
    }
    final scanned = m.version;
    for (var i = 0; i < 3; i++) {
      m.run((s) => insertText(s, 'line $i\n'));
    }
    while (m.foldRanges.length == 0) {
      expect(executor.runOne(), isTrue);
    }
    expect(m.foldRanges.version, scanned + 3);
    expect(m.foldRanges.version, m.version);
    // Mapped, not dropped and scanned again: the worker read the text of
    // one scan, of the version the scan started on.
    final units = CoreStats.foldScanUnits;
    CoreStats.reset();
    FoldScan(
      CodeDocument.fromRaw(raw),
      LanguageProfile.forLanguage('go'),
      tabSize: 4,
    ).run();
    expect(units, CoreStats.foldScanUnits);
    final fresh = FoldScan(
      m.doc,
      LanguageProfile.forLanguage('go'),
      tabSize: 4,
    ).run();
    final touched = m.changesSince(scanned)!.splices(CodeDocument.fromRaw(raw));
    for (var i = 0; i < fresh.headers.length; i++) {
      final h = fresh.headers[i];
      if (h < touched.firstLine + 4) continue;
      expect(m.foldRanges.startingAt(h)?.lastHidden, fresh.lastHidden[i]);
    }

    // Cells: 3,000 new lines take two steps; an edit inside the part
    // already scanned splits the late result into two runs. Wrapped rows
    // show which lines have exact cells (2 rows) and which the length
    // estimate (1 row).
    final big = CodeModel('end', options: const CodeModelOptions(tabSize: 8))
      ..setWrapMetrics(
        const WrapMetrics(
          wrap: true,
          width: 100,
          narrowAdvance: 10,
          wideAdvance: 17,
        ),
      );
    addTearDown(big.dispose);
    executor.flush();
    big.run((s) => insertText(s, 'a\tb\t日本\n' * 3000));
    CoreStats.reset();
    while (CoreStats.cellScanUnits == 0) {
      expect(executor.runOne(), isTrue);
    }
    expect(big.rows.ownRows(50), 1);
    final mid = big.doc.lineStart(100);
    big.run(
      (s) =>
          s.update(changes: ChangeSet([Change(mid, mid, 'x')], s.doc.length)),
    );
    final edited = big.rows.ownRows(100);
    expect(executor.runOne(), isTrue);
    expect(executor.runOne(), isTrue);
    expect(big.rows.ownRows(50), 2);
    expect(big.rows.ownRows(101), 2);
    expect(big.rows.ownRows(100), edited);
    executor.flush();
    for (var l = 0; l < 3000; l++) {
      expect(big.rows.ownRows(l), 2, reason: 'line $l');
    }
  });

  // EX7.
  test('syntax set later needs no new text', () {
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

  // B.7.2: the step that leaves highlighting with nothing due posts an
  // idle result, even with no line changed, so the UI can tell
  // `debugSpansSettled`; a whole pass over the engine's limit too. The
  // web runs no whole pass, so there its window is the last step.
  test('the last highlight step posts an idle result', () {
    List<(bool, bool)> run(DocWorker worker, Object message) {
      final posted = <Object>[];
      worker.receive(message);
      while (worker.step(1 << 16, posted.add)) {}
      return [
        for (final r in posted.whereType<SpansResult>()) (r.whole, r.idle),
      ];
    }

    final window = _web ? [(false, true)] : [(false, false), (true, true)];
    const go = DocSettings(language: 'go', syntax: _engine);
    final worker = DocWorker()..receive(DocInit(0, codeLines(50), go));
    expect(run(worker, const DocHint(0, 9)), window);
    expect(run(worker, const DocScanNow(0)), [
      (!_web, true),
    ], reason: 'no line changed: one empty idle result');

    const limited = DocSettings(language: 'go', syntax: _limited);
    final over = DocWorker()..receive(DocInit(0, codeLines(50), limited));
    expect(run(over, const DocHint(0, 9)), window);
    expect(CoreStats.wholePassesStarted, _web ? 0 : 2);
  });

  // EX9.
  test('results never land mid-dispatch', () {
    final m = CodeModel(
      codeLines(8000),
      options: const CodeModelOptions(language: 'go'),
    );
    addTearDown(m.dispose);
    while (CoreStats.foldScanUnits == 0) {
      expect(executor.runOne(), isTrue);
    }
    final v = m.version;
    m
      ..run((s) => insertText(s, 'func a() {\n}\n'))
      ..run((s) => insertText(s, 'x'));
    expect(m.version, v + 2);
    expect(m.foldRanges.length, 0);
    while (m.foldRanges.length == 0) {
      expect(executor.runOne(), isTrue);
    }
    expect(m.foldRanges.version, v + 2);

    // A listener that runs the worker to idle inside a dispatch: the
    // result posted there waits for the dispatch to end.
    final late = CodeModel(
      codeLines(8000),
      options: const CodeModelOptions(language: 'go'),
    );
    addTearDown(late.dispose);
    CoreStats.reset();
    while (CoreStats.foldScanUnits == 0) {
      expect(executor.runOne(), isTrue);
    }
    final seen = <int>[];
    late.addListener((u) {
      seen.add(u.version);
      while (executor.runOne()) {}
      expect(late.foldRanges.length, 0);
    });
    late.run((s) => insertText(s, 'x'));
    expect(seen, [1]);
    expect(late.foldRanges.length, greaterThan(0));
    expect(late.foldRanges.version, late.version);
  });
}
