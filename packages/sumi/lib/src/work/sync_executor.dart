import 'package:sumi/src/work/executor.dart';

/// Tests: queues sends and runs nothing until asked, so a test can hold a
/// result in flight while edits land (A-D23). Counts steps. Results are
/// delivered by [runOne] and [flush], never inside `send`.
final class SyncExecutor implements Executor {
  /// An idle executor.
  new();

  @override
  WorkerHandle start(
    Worker Function() create,
    void Function(Object result) onResult, {
    void Function(Object error, StackTrace stack)? onError,
  }) => throw UnimplementedError();

  /// Runs one queued message, or one step of one worker (delivering what
  /// it posts); false when idle.
  bool runOne() => throw UnimplementedError();

  /// Runs until every worker is idle and every result is delivered.
  void flush() => throw UnimplementedError();

  /// Worker steps run so far.
  int get steps => throw UnimplementedError();
}
