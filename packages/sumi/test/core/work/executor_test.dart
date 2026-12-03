import 'package:sumi/core.dart';
import 'package:sumi/src/work/doc_worker.dart';
import 'package:sumi/src/work/messages.dart';
import 'package:sumi/src/work/sliced_executor.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// The messages of a short session: open, edit, scan.
List<Object> _session() {
  final raw = codeLines(400);
  final doc = CodeDocument.fromRaw(raw);
  final edit = ChangeSet(const [Change(0, 0, 'func top() {\n}\n')], doc.length);
  return [
    DocInit(0, raw, const DocSettings(language: 'go')),
    const DocHint(0, 60),
    DocChange(1, edit),
    const DocScanNow(1),
  ];
}

/// A worker that throws on its [failAt]th step, else posts its step count.
final class _Counting implements Worker {
  new(this.failAt);

  final int failAt;
  int _steps = 0;
  int _pending = 0;

  @override
  void receive(Object message) => _pending += message as int;

  @override
  bool step(int budget, void Function(Object result) post) {
    if (_pending == 0) return false;
    _steps++;
    if (_steps == failAt) throw StateError('step $failAt');
    _pending--;
    post(_steps);
    return _pending > 0;
  }
}

Worker _failsThird() => _Counting(3);
Worker _neverFails() => _Counting(-1);

/// A hand-driven schedule: ticks queue until the test runs them.
final class _Ticks {
  final List<void Function()> queue = [];
  void schedule(void Function() tick) => queue.add(tick);
  void runAll() {
    for (var i = 0; i < 100000 && queue.isNotEmpty; i++) {
      queue.removeAt(0)();
    }
    expect(queue, isEmpty, reason: 'the ticks end');
  }
}

void main() {
  setUp(() {
    CoreStats.reset();
    debugDefaultExecutor = SyncExecutor();
  });

  // EX1 (sync and sliced; the isolate half is test/vm/work).
  test('sync and sliced agree', () {
    final sync = SyncExecutor();
    final fromSync = <Object>[];
    final a = sync.start(DocWorker.create, fromSync.add);
    _session().forEach(a.send);
    sync.flush();

    final ticks = _Ticks();
    final sliced = SlicedExecutor(budget: 4096, schedule: ticks.schedule);
    final fromSliced = <Object>[];
    final b = sliced.start(DocWorker.create, fromSliced.add);
    _session().forEach(b.send);
    ticks.runAll();

    expect(fromSliced.map((r) => r.runtimeType), [
      for (final r in fromSync) r.runtimeType,
    ]);
    final scanA = fromSync.whereType<FoldScanResult>().last;
    final scanB = fromSliced.whereType<FoldScanResult>().last;
    expect(scanB.headers, scanA.headers);
    expect(scanB.lastHidden, scanA.lastHidden);
  });

  // EX2.
  test('a step stays in budget', () {
    final ticks = _Ticks();
    const budget = 1 << 12;
    final sliced = SlicedExecutor(budget: budget, schedule: ticks.schedule);
    final h = sliced.start(DocWorker.create, (_) {});
    _session().forEach(h.send);
    ticks.runAll();
    expect(CoreStats.workerSteps, greaterThan(1));
    // EX2: budget + 32 + the longest line of the session's documents.
    final raw = codeLines(400);
    var longest = 0;
    for (final line in ['func top() {', ...raw.split('\n')]) {
      if (line.length > longest) longest = line.length;
    }
    expect(longest, lessThan(100));
    expect(
      CoreStats.workerUnitsPerStepMax,
      lessThanOrEqualTo(budget + 32 + longest),
    );
  });

  // EX3, the web half (Chrome only).
  test('the web gets slices', testOn: 'browser', () {
    debugDefaultExecutor = null;
    expect(platformExecutor(), isA<SlicedExecutor>());
  });

  // EX8.
  test('a throwing job stops alone', () {
    final sync = SyncExecutor();
    final errors = <Object>[];
    final good = <Object>[];
    final bad = sync.start(
      _failsThird,
      (_) {},
      onError: (e, _) => errors.add(e),
    );
    final ok = sync.start(_neverFails, good.add);
    bad.send(10);
    ok.send(10);
    sync.flush();
    expect(errors, hasLength(1));
    expect(good, hasLength(10));
    final late = <Object>[];
    final stopped = sync.start(_neverFails, late.add)..send(5);
    sync.runOne();
    stopped.stop();
    final seen = late.length;
    sync.flush();
    expect(late.length, seen);
  });
}
