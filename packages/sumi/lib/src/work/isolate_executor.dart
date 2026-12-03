import 'package:sumi/src/work/executor.dart';

/// One long-lived isolate per app hosting every worker; steps of [budget]
/// units, yielding to its event loop between steps (desktop). Internal:
/// imported only by `executor_io.dart` and by tests under `test/vm/`;
/// hosts reach [shared] only through `platformExecutor()` (decision 3,
/// A-D9); tests build a fresh one. The only file under `lib/` that may
/// import `dart:isolate` (PK2).
final class IsolateExecutor implements Executor {
  /// An executor whose isolate starts with its first worker.
  new({this.budget = 1 << 20});

  /// The app's one executor.
  static final IsolateExecutor shared = IsolateExecutor();

  /// Units a step may spend.
  final int budget;

  @override
  WorkerHandle start(
    Worker Function() create,
    void Function(Object result) onResult, {
    void Function(Object error, StackTrace stack)? onError,
  }) => throw UnimplementedError();
}
