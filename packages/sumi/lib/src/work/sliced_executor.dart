import 'dart:async';

import 'package:sumi/src/work/executor.dart';
import 'package:sumi/src/work/worker_pool.dart';

/// Runs one step of [budget] units per tick on this isolate (the web).
/// Internal: reached through `platformExecutor()`; tests import this file
/// and pass a hand-driven [schedule].
///
/// A tick hands every queued message to its worker, then runs one step of
/// one worker, and asks for another tick while work is left.
final class SlicedExecutor implements Executor {
  /// Steps of [budget] units, each tick asked for through [schedule].
  new({this.budget = 1 << 16, this.schedule = Timer.run}) {
    _pool = WorkerPool(onWork: _ask);
  }

  /// Units a step may spend.
  final int budget;

  /// Asks for one tick.
  final void Function(void Function()) schedule;

  late final WorkerPool _pool;
  bool _asked = false;

  @override
  WorkerHandle start(
    Worker Function() create,
    void Function(Object result) onResult, {
    void Function(Object error, StackTrace stack)? onError,
  }) => _pool.start(create, onResult, onError);

  void _ask() {
    if (_asked) return;
    _asked = true;
    schedule(_tick);
  }

  void _tick() {
    _asked = false;
    _pool
      ..deliverAll()
      ..stepOne(budget);
    if (_pool.hasWork) _ask();
  }
}
