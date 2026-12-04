import 'dart:async';

import 'package:sumi/core.dart';
import 'package:sumi/src/work/doc_worker.dart';
import 'package:sumi/src/work/messages.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// A stand-in highlighter: every line one span of style 1.
final class _OneSpan implements SyntaxEngine {
  const new();

  @override
  LineTokenizer? get lineTokenizer => null;

  @override
  int? get wholePassLimit => null;

  @override
  List<LineSpans?> highlightLines(List<String> lines) => [
    for (final l in lines) LineSpans.fromList([0, l.length, 1]),
  ];
}

SyntaxEngine _engine(String language) => const _OneSpan();

/// Whether this runs on the web, where no whole pass runs (B.7.2).
const bool _web = bool.fromEnvironment('dart.library.js_interop');

void main() {
  late SyncExecutor executor;
  late List<CodeLogLine> lines;
  var now = 0;

  setUp(() {
    CoreStats.reset();
    executor = SyncExecutor();
    debugDefaultExecutor = executor;
    lines = [];
    now = 0;
  });

  /// Lines to [lines], on a clock the test moves.
  void listen() {
    CodeLog.sink = lines.add;
    CodeLog.debugClock = () => now;
  }

  /// Lines to [lines], every clock read [CodeLog.every] after the last:
  /// all timed work is slow, and no line is held back.
  void listenSlow() {
    CodeLog.sink = lines.add;
    CodeLog.debugClock = () => now += CodeLog.every;
  }

  Iterable<String?> whats() => lines.map((l) => l.attrs['what']);

  group('the log', () {
    test('without a sink nothing is timed or built', () {
      var reads = 0;
      CodeLog.debugClock = () => reads++;
      final started = CodeLog.start();
      expect(started, -1);
      CodeLog.slow('layout', started, () => fail('attrs built'));
      CodeLog.odd('editor odd', () => fail('attrs built'));
      CodeLog.worked('worker read', 5, () => fail('attrs built'));
      expect(reads, 0);
    });

    test('work under its limit writes nothing, at it one line', () {
      listen();
      final started = CodeLog.start();
      now = CodeLog.uiLimit - 1;
      CodeLog.slow('layout', started, () => fail('attrs built'));
      expect(lines, isEmpty);
      now = CodeLog.uiLimit;
      CodeLog.slow('layout', started, () => {'lines': '3'});
      expect(lines.single.level, CodeLogLevel.warn);
      expect(lines.single.message, 'editor slow');
      expect(lines.single.attrs, {'what': 'layout', 'ms': '16', 'lines': '3'});
    });

    test('a kind is written once a while, the rest counted on its next', () {
      listen();
      void slowFor(int micros) {
        final started = CodeLog.start();
        now += micros;
        CodeLog.slow('paint', started, () => const {});
      }

      slowFor(20000);
      slowFor(90000);
      slowFor(30000);
      expect(lines, hasLength(1));
      // Another kind is not held by this one.
      CodeLog.odd('editor refused a stale edit', () => const {});
      expect(lines, hasLength(2));
      now += CodeLog.every;
      slowFor(20000);
      expect(lines, hasLength(3));
      expect(lines.last.attrs, {
        'what': 'paint',
        'ms': '20',
        'more': '2',
        'worstMs': '90',
      });
      now += CodeLog.every;
      slowFor(20000);
      expect(lines.last.attrs, {'what': 'paint', 'ms': '20'});
    });

    test('over all kinds a burst, then one a while', () {
      listen();
      for (var i = 0; i < CodeLog.burst + 2; i++) {
        CodeLog.odd('odd $i', () => const {});
      }
      expect(lines, hasLength(CodeLog.burst));
      now += CodeLog.every;
      CodeLog.odd('odd ${CodeLog.burst}', () => const {});
      CodeLog.odd('odd ${CodeLog.burst + 1}', () => const {});
      expect(lines, hasLength(CodeLog.burst + 1));
      expect(lines.last.message, 'odd ${CodeLog.burst}');
      expect(lines.last.attrs, {'more': '1'});
    });

    test("the counters' reset takes the sink away", () {
      listen();
      CoreStats.reset();
      expect(CodeLog.on, isFalse);
      expect(CodeLog.debugClock, isNull);
    });
  });

  group('a document', () {
    test('logs a slow open and a slow edit with its shape only', () {
      listenSlow();
      CodeLog.workerLimit = CodeLog.every * 1000;
      final m = CodeModel(
        'one\ntwo\n',
        options: const CodeModelOptions(language: 'go'),
      );
      expect(m.run((s) => insertText(s, 'x')), isTrue);
      final open = lines.firstWhere((l) => l.attrs['what'] == 'open');
      expect(open.level, CodeLogLevel.warn);
      expect(open.attrs, containsPair('lines', '3'));
      expect(open.attrs, containsPair('chars', '8'));
      expect(open.attrs, containsPair('lang', 'go'));
      final edit = lines.firstWhere((l) => l.attrs['what'] == 'edit');
      expect(edit.attrs, containsPair('event', 'type'));
      expect(edit.attrs, containsPair('chars', '9'));
    });

    test('logs nothing while nothing is slow', () {
      listen();
      final m = CodeModel(
        codeLines(200),
        options: const CodeModelOptions(language: 'go', syntax: _engine),
      )..hint(0, 40);
      executor.flush();
      m
        ..run((s) => insertText(s, 'x'))
        ..scanFolds();
      executor.flush();
      expect(lines, isEmpty);
    });

    test("logs its worker's slow steps", () {
      listenSlow();
      // Only the worker's lines: the UI's would use up the burst.
      CodeLog.uiLimit = CodeLog.every * 1000;
      CodeModel(
        codeLines(200),
        options: const CodeModelOptions(language: 'go', syntax: _engine),
      ).hint(0, 40);
      executor.flush();
      expect(
        whats().toSet(),
        containsAll([
          'worker read',
          'worker cells',
          'worker fold scan',
          'worker highlight view',
          if (!_web) 'worker highlight all',
        ]),
      );
      final read = lines.firstWhere((l) => l.attrs['what'] == 'worker read');
      expect(read.level, CodeLogLevel.info);
      expect(read.attrs, containsPair('lines', '200'));
      expect(read.attrs, containsPair('lang', 'go'));
      final cells = lines.firstWhere((l) => l.attrs['what'] == 'worker cells');
      expect(int.parse(cells.attrs['spent']!), greaterThan(0));
    });

    test('logs a refused stale edit', () {
      listen();
      final m = CodeModel('abc');
      final stale = insertText(m.state, 'x');
      expect(m.run((s) => insertText(s, 'y')), isTrue);
      expect(m.dispatch(stale), isFalse);
      expect(lines.single.level, CodeLogLevel.warn);
      expect(lines.single.message, 'editor refused a stale edit');
      expect(lines.single.attrs, {'event': 'type', 'lines': '1', 'chars': '4'});
    });

    test("logs a worker's failed job, and the zone still gets the error", () {
      listen();
      final errors = <Object>[];
      runZonedGuarded(() {
        CodeModel(
          'func f() {}',
          options: CodeModelOptions(
            language: 'go',
            syntax: (_) => throw StateError('no engine'),
          ),
        ).hint(0, 0);
        executor.flush();
      }, (e, _) => errors.add(e));
      expect(errors, isNotEmpty);
      final line = lines.singleWhere(
        (l) => l.message == 'editor worker failed',
      );
      expect(line.attrs, {'lines': '1', 'chars': '11', 'lang': 'go'});
    });

    test('never logs its text', () {
      listenSlow();
      CodeLog.workerLimit = 0;
      const marker = 'zebraQuartz';
      final m = CodeModel(
        'func $marker() {\n\treturn "$marker"\n}\n',
        options: const CodeModelOptions(language: 'go', syntax: _engine),
      )..hint(0, 3);
      executor.flush();
      final stale = insertText(m.state, marker);
      m
        ..run((s) => insertText(s, marker))
        ..dispatch(stale)
        ..fold(0)
        ..scanFolds();
      executor.flush();
      expect(lines, isNotEmpty);
      for (final line in lines) {
        expect('$line', isNot(contains(marker)));
      }
    });
  });

  group('the worker', () {
    List<Object> run(DocSettings settings) {
      final posted = <Object>[];
      final worker = DocWorker()..receive(DocInit(0, codeLines(50), settings));
      while (worker.step(1 << 16, posted.add)) {}
      return posted;
    }

    test('reads no clock and reports nothing unless asked', () {
      var reads = 0;
      CodeLog.debugClock = () => reads++;
      final posted = run(const DocSettings(language: 'go'));
      expect(posted.whereType<WorkReport>(), isEmpty);
      expect(reads, 0);
    });

    test('reports what took its limit or longer', () {
      CodeLog.debugClock = () => now += 50;
      expect(
        run(const DocSettings(language: 'go', reportOver: 51))
            .whereType<WorkReport>(),
        isEmpty,
      );
      final reports = run(const DocSettings(language: 'go', reportOver: 50))
          .whereType<WorkReport>()
          .toList();
      expect(reports.first.what, 'worker read');
      expect(reports.first.micros, 50);
      expect(reports.first.lines, 50);
      expect(reports.map((r) => r.what), contains('worker fold scan'));
    });
  });
}
