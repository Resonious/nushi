import 'package:sumi/src/work/executor.dart';
import 'package:sumi/src/work/worker_pool.dart';

/// Tests: queues sends and runs nothing until asked, so a test can hold a
/// result in flight while edits land (A-D23). Counts steps. Results are
/// delivered by [runOne] and [flush], never inside `send`.
final class SyncExecutor implements Executor {
  /// An idle executor.
  new();

  /// Units a step may spend: the web's slice.
  static const int budget = 1 << 16;

  /// [flush]'s bound: a worker still busy after this many runs is stuck,
  /// and the test fails rather than hangs.
  static const int maxRuns = 1 << 24;

  final WorkerPool _pool = WorkerPool();

  @override
  WorkerHandle start(
    Worker Function() create,
    void Function(Object result) onResult, {
    void Function(Object error, StackTrace stack)? onError,
  }) => _pool.start(create, onResult, onError);

  /// Runs one queued message, or one step of one worker (delivering what
  /// it posts); false when idle.
  bool runOne() => _pool.deliverOne() || _pool.stepOne(budget);

  /// Runs until every worker is idle and every result is delivered.
  /// Throws a StateError after [maxRuns] runs.
  void flush() {
    for (var i = 0; i < maxRuns; i++) {
      if (!runOne()) return;
    }
    throw StateError('SyncExecutor.flush: still busy after $maxRuns runs');
  }

  /// Worker steps run so far.
  int get steps => _pool.steps;
}
