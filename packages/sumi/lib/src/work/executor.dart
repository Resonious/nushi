import 'dart:async';

/// A background worker: its own state, fed by messages; work in bounded
/// steps (A.11.1).
abstract interface class Worker {
  /// A message from the UI side (only plain data: no dart:ui object, no
  /// closure capturing one).
  void receive(Object message);

  /// Does at most [budget] units of pending work (UTF-16 units read plus
  /// 32 a line), posting results; false when idle.
  bool step(int budget, void Function(Object result) post);
}

/// Starts workers; the one way the package runs anything off the caller's
/// stack.
abstract interface class Executor {
  /// Starts a worker built by [create], a top-level or static function.
  /// Results arrive on [onResult] on the UI isolate, in order, never while
  /// the caller of `send` is still on the stack. A throw from the worker's
  /// `receive` or `step` is caught per worker and reported once on
  /// [onError]; the worker is then fed no more work, and every other worker
  /// goes on.
  WorkerHandle start(
    Worker Function() create,
    void Function(Object result) onResult, {
    void Function(Object error, StackTrace stack)? onError,
  });
}

/// A started worker.
abstract interface class WorkerHandle {
  /// Queues [message] for the worker (counted in CoreStats.workerMessages).
  void send(Object message);

  /// No onResult or onError call happens after stop returns; the isolate
  /// side discards messages for a stopped worker.
  void stop();
}

/// Reports a worker's [error] through [onError], or to the zone when there
/// is none, so an error is never lost. Not exported: the executors' own.
void reportWorkerError(
  void Function(Object error, StackTrace stack)? onError,
  Object error,
  StackTrace stack,
) {
  if (onError != null) {
    onError(error, stack);
  } else {
    Zone.current.handleUncaughtError(error, stack);
  }
}
