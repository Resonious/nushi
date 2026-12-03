// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sumi/src/stats.dart';
import 'package:sumi/src/work/executor.dart';
import 'package:sumi/src/work/messages.dart';
import 'package:sumi/src/work/send_count.dart';
import 'package:sumi/src/work/sliced_executor.dart';

/// One long-lived isolate per app hosting every worker; steps of [budget]
/// units, yielding to its event loop between steps (desktop). Internal:
/// imported only by `executor_io.dart` and by tests under `test/vm/`;
/// hosts reach [shared] only through `platformExecutor()` (decision 3,
/// A-D9); tests build a fresh one. The only file under `lib/` that may
/// import `dart:isolate` (PK2).
///
/// Inside the isolate a `SlicedExecutor` runs the workers, one step a
/// tick of its event loop. Each result carries the highlight counters
/// spent since the last one (A.14), and a `SpansResult`'s arrays travel
/// as `TransferableTypedData`. The UI side holds no port open while no
/// worker runs, so an idle executor never keeps its isolate alive.
final class IsolateExecutor implements Executor {
  /// An executor whose isolate starts with its first worker.
  new({this.budget = 1 << 20});

  /// The app's one executor.
  static final IsolateExecutor shared = IsolateExecutor();

  /// Units a step may spend.
  final int budget;

  RawReceivePort? _port;
  SendPort? _toIsolate;
  final List<Object> _early = [];
  final Map<int, _Handle> _handles = {};
  int _nextId = 0;

  @override
  WorkerHandle start(
    Worker Function() create,
    void Function(Object result) onResult, {
    void Function(Object error, StackTrace stack)? onError,
  }) {
    final port = _port ??= _spawn();
    final handle = _Handle(this, _nextId++, onResult, onError);
    _handles[handle.id] = handle;
    port.keepIsolateAlive = true;
    _post(_Start(handle.id, create));
    return handle;
  }

  RawReceivePort _spawn() {
    final port = RawReceivePort(_receive, 'sumi executor');
    unawaited(
      Isolate.spawn(_main, (
        port.sendPort,
        budget,
      ), debugName: 'sumi').then<void>((_) {}, onError: _spawnFailed),
    );
    return port;
  }

  void _spawnFailed(Object error, StackTrace stack) {
    for (final handle in _handles.values.toList()) {
      handle
        .._report(error, stack)
        ..stop();
    }
  }

  void _post(Object message) {
    final to = _toIsolate;
    if (to == null) {
      _early.add(message);
    } else {
      to.send(message);
    }
  }

  void _receive(Object? message) {
    switch (message) {
      case SendPort():
        _toIsolate = message;
        _early
          ..forEach(message.send)
          ..clear();
      case _Result(:final id, :final result, :final counters):
        _addCounters(counters);
        _handles[id]?._onResult(_fromWire(result));
      case _Failed(:final id, :final error, :final stack):
        final remote = RemoteError(error, stack);
        _handles[id]?._report(remote, remote.stackTrace);
    }
  }

  void _stop(_Handle handle) {
    if (_handles.remove(handle.id) == null) return;
    _post(_Stop(handle.id));
    if (_handles.isEmpty) _port?.keepIsolateAlive = false;
  }

  /// The isolate's entry: workers in a sliced executor whose ticks run on
  /// this isolate's event loop.
  static void _main((SendPort, int) args) {
    final (toUi, budget) = args;
    var sent = _highlightCounters();
    void send(Object message) {
      final now = _highlightCounters();
      final delta = Int32List(now.length);
      for (var i = 0; i < now.length; i++) {
        delta[i] = now[i] - sent[i];
      }
      sent = now;
      toUi.send(switch (message) {
        _Result(:final id, :final result) => _Result(id, result, delta),
        _ => message,
      });
    }

    final executor = SlicedExecutor(budget: budget);
    final handles = <int, WorkerHandle>{};
    void receive(Object? message) {
      switch (message) {
        case _Start(:final id, :final create):
          handles[id] = executor.start(
            create,
            (result) => send(_Result(id, _toWire(result), null)),
            onError: (error, stack) =>
                send(_Failed(id, error.toString(), stack.toString())),
          );
        case _Send(:final id, :final message):
          handles[id]?.send(message);
        case _Stop(:final id):
          handles.remove(id)?.stop();
      }
    }

    toUi.send(RawReceivePort(receive, 'sumi workers').sendPort);
  }
}

/// A worker on the isolate, seen from the UI side.
final class _Handle implements WorkerHandle {
  new(this._executor, this.id, this._onResult, this._onError);

  final IsolateExecutor _executor;
  final int id;
  final void Function(Object result) _onResult;
  final void Function(Object error, StackTrace stack)? _onError;

  @override
  void send(Object message) {
    countSent(message);
    if (_executor._handles.containsKey(id)) {
      _executor._post(_Send(id, message));
    }
  }

  @override
  void stop() => _executor._stop(this);

  void _report(Object error, StackTrace stack) {
    final onError = _onError;
    if (onError != null) {
      onError(error, stack);
    } else {
      Zone.current.handleUncaughtError(error, stack);
    }
  }
}

final class _Start {
  new(this.id, this.create);
  final int id;
  final Worker Function() create;
}

final class _Send {
  new(this.id, this.message);
  final int id;
  final Object message;
}

final class _Stop {
  new(this.id);
  final int id;
}

final class _Result {
  new(this.id, this.result, this.counters);
  final int id;
  final Object result;

  /// The highlight counters spent since the last result.
  final Int32List? counters;
}

final class _Failed {
  new(this.id, this.error, this.stack);
  final int id;
  final String error;
  final String stack;
}

/// A `SpansResult` with its arrays moved, not copied.
final class _SpansWire {
  new(SpansResult r)
    : version = r.version,
      whole = r.whole,
      idle = r.idle,
      lines = TransferableTypedData.fromList([r.lines]),
      chunks = TransferableTypedData.fromList([r.chunks]),
      offsets = TransferableTypedData.fromList([r.offsets]),
      spans = TransferableTypedData.fromList([r.spans]);

  final int version;
  final bool whole;
  final bool idle;
  final TransferableTypedData lines;
  final TransferableTypedData chunks;
  final TransferableTypedData offsets;
  final TransferableTypedData spans;

  SpansResult get result => SpansResult(
    version,
    lines.materialize().asInt32List(),
    chunks.materialize().asInt32List(),
    offsets.materialize().asInt32List(),
    spans.materialize().asUint32List(),
    whole: whole,
    idle: idle,
  );
}

Object _toWire(Object result) =>
    result is SpansResult ? _SpansWire(result) : result;

Object _fromWire(Object result) =>
    result is _SpansWire ? result.result : result;

/// The counters that travel back from the isolate (A.14), in order.
List<int> _highlightCounters() => [
  CoreStats.linesTokenized,
  CoreStats.highlightUnits,
  CoreStats.engineBuilds,
  CoreStats.wholePassesStarted,
  CoreStats.spanLinesPosted,
];

void _addCounters(Int32List? delta) {
  if (delta == null) return;
  CoreStats.linesTokenized += delta[0];
  CoreStats.highlightUnits += delta[1];
  CoreStats.engineBuilds += delta[2];
  CoreStats.wholePassesStarted += delta[3];
  CoreStats.spanLinesPosted += delta[4];
}
