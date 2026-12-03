import 'dart:async';

import 'package:sumi/src/work/executor.dart';

/// Runs one step of [budget] units per tick on this isolate (the web).
/// Internal: reached through `platformExecutor()`; tests import this file
/// and pass a hand-driven [schedule].
final class SlicedExecutor implements Executor {
  /// Steps of [budget] units, each tick asked for through [schedule].
  new({this.budget = 1 << 16, this.schedule = Timer.run});

  /// Units a step may spend.
  final int budget;

  /// Asks for one tick.
  final void Function(void Function()) schedule;

  @override
  WorkerHandle start(
    Worker Function() create,
    void Function(Object result) onResult, {
    void Function(Object error, StackTrace stack)? onError,
  }) => throw UnimplementedError();
}
