// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:collection';

import 'package:sumi/src/stats.dart';
import 'package:sumi/src/work/executor.dart';
import 'package:sumi/src/work/job_failure.dart';
import 'package:sumi/src/work/send_count.dart';

/// A worker whose pending work may wait behind every other worker's
/// (A.11.2: every document's view window runs before any whole pass).
abstract interface class Deferrable implements Worker {
  /// Whether all the worker's pending work may wait.
  bool get deferrable;
}

/// The workers of one executor on one isolate, with their queued
/// messages: the scheduling `SyncExecutor` and `SlicedExecutor` share
/// (and `IsolateExecutor` runs inside its isolate).
///
/// Messages go to their worker in the order sent, before any step; a step
/// goes to the next busy worker in turn, one that is not [Deferrable]
/// first. What a step posts is delivered after it returns. A throw from a
/// worker's `receive` or `step` stops that worker and is reported once; a
/// posted [JobFailure] is reported and the worker goes on.
final class WorkerPool {
  /// A pool that calls [onWork] whenever a message is queued.
  new({this.onWork});

  /// Called when a message is queued (a sliced executor asks for a tick).
  final void Function()? onWork;

  final Queue<(PoolHandle, Object)> _inbox = Queue();
  final List<PoolHandle> _live = [];
  int _turn = 0;

  /// Steps run so far.
  int steps = 0;

  /// Builds a worker with [create] and adds it.
  PoolHandle start(
    Worker Function() create,
    void Function(Object result) onResult,
    void Function(Object error, StackTrace stack)? onError,
  ) {
    final handle = PoolHandle._(this, create(), onResult, onError);
    _live.add(handle);
    return handle;
  }

  /// Whether a message is queued or a worker has work left.
  bool get hasWork => _inbox.isNotEmpty || _live.any((h) => h._busy);

  /// Hands one queued message to its worker; false when none is queued.
  bool deliverOne() {
    while (_inbox.isNotEmpty) {
      final (handle, message) = _inbox.removeFirst();
      if (!handle._live) continue;
      try {
        handle.worker.receive(message);
        handle._busy = true;
      } on Object catch (e, s) {
        _fail(handle, e, s);
      }
      return true;
    }
    return false;
  }

  /// Hands every queued message to its worker.
  void deliverAll() {
    while (deliverOne()) {}
  }

  /// Runs one step of [budget] units of the next busy worker and delivers
  /// what it posted; false when every worker is idle.
  bool stepOne(int budget) {
    final handle = _nextBusy();
    if (handle == null) return false;
    steps++;
    CoreStats.workerSteps++;
    final posted = <Object>[];
    try {
      handle._busy = handle.worker.step(budget, posted.add);
    } on Object catch (e, s) {
      _deliver(handle, posted);
      _fail(handle, e, s);
      return true;
    }
    _deliver(handle, posted);
    return true;
  }

  PoolHandle? _nextBusy() {
    PoolHandle? deferred;
    final n = _live.length;
    for (var i = 0; i < n; i++) {
      final handle = _live[(_turn + i) % n];
      if (!handle._busy) continue;
      final worker = handle.worker;
      if (worker is Deferrable && worker.deferrable) {
        deferred ??= handle;
        continue;
      }
      _turn = (_turn + i + 1) % n;
      return handle;
    }
    if (deferred != null) _turn = (_live.indexOf(deferred) + 1) % n;
    return deferred;
  }

  void _deliver(PoolHandle handle, List<Object> posted) {
    for (final result in posted) {
      if (!handle._live) return;
      if (result is JobFailure) {
        handle._report(result.error, result.stack);
      } else {
        handle._onResult(result);
      }
    }
  }

  void _fail(PoolHandle handle, Object error, StackTrace stack) {
    if (!handle._live) return;
    _remove(handle);
    handle._report(error, stack);
  }

  void _send(PoolHandle handle, Object message) {
    countSent(message);
    if (!handle._live) return;
    _inbox.add((handle, message));
    onWork?.call();
  }

  void _remove(PoolHandle handle) {
    if (!handle._live) return;
    handle._live = false;
    final at = _live.indexOf(handle);
    _live.removeAt(at);
    if (at < _turn) _turn--;
    if (_live.isEmpty || _turn >= _live.length) _turn = 0;
  }
}

/// A worker started in a [WorkerPool].
final class PoolHandle implements WorkerHandle {
  new _(this._pool, this.worker, this._onResult, this._onError);

  final WorkerPool _pool;

  /// The worker.
  final Worker worker;

  final void Function(Object result) _onResult;
  final void Function(Object error, StackTrace stack)? _onError;

  bool _live = true;
  bool _busy = false;

  @override
  void send(Object message) => _pool._send(this, message);

  @override
  void stop() => _pool._remove(this);

  /// Reports through onError, or to the zone when there is none, so an
  /// error is never lost.
  void _report(Object error, StackTrace stack) {
    final onError = _onError;
    if (onError != null) {
      onError(error, stack);
    } else {
      Zone.current.handleUncaughtError(error, stack);
    }
  }
}
