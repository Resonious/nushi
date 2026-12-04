import 'package:meta/meta.dart';

/// How a [CodeLogLine] reads in the host's log.
enum CodeLogLevel {
  /// Worth knowing afterwards: slow work off the UI's isolate.
  info,

  /// Something a user could have felt, or that should not happen: slow
  /// work on the UI's isolate, a refused edit, a failed worker.
  warn,
}

/// One line for the host's log: what happened, in numbers and in names
/// the package or the host made up (a language id, an edit's event).
/// Never text of the document, a file's name or what was typed.
@immutable
final class CodeLogLine {
  /// [message] at [level] with [attrs].
  const new(this.level, this.message, this.attrs);

  /// How it reads.
  final CodeLogLevel level;

  /// What happened: `editor slow`, or the odd thing by name.
  final String message;

  /// The numbers: `what`, `ms`, the document's `lines` and `chars`
  /// (UTF-16 units) and `lang`, and what the kind of work adds. After
  /// lines of the same kind were held back, `more` (how many) and, for
  /// slow work, `worstMs`.
  final Map<String, String> attrs;

  @override
  String toString() => '${level.name} $message $attrs';
}

/// The package's log. The host sets [sink] once, before it builds a
/// controller; while it is null nothing is timed and nothing is built.
///
/// Two kinds of line. `editor slow`: a piece of work that took its limit
/// or longer, with what it was ([uiLimit] for work on the UI's isolate:
/// opening, an edit, a result landing, a fold, layout, paint; [workerLimit]
/// for a worker's step: reading the text, cells, the fold scan,
/// highlighting). And the odd things by name: an edit refused as stale, a
/// third layout cycle, an input method's window sent again, a worker's job
/// that threw.
///
/// A kind of line is written at most once every [every]; over all kinds
/// at most [burst] lines, then one every [every]. What is held back is
/// counted on the kind's next line, so work that is slow at every frame
/// cannot flood the host's log.
///
/// Statics, as `CoreStats`: an app has one log. A worker's isolate has its
/// own copy with no sink, so a worker reports its slow steps as results
/// (`WorkReport`) and the document's model writes them here.
abstract final class CodeLog {
  /// Where lines go; null: no logging, no timing.
  static void Function(CodeLogLine line)? sink;

  /// Microseconds from which work on the UI's isolate is slow: a frame at
  /// 60 Hz.
  static int uiLimit = 16000;

  /// Microseconds from which a worker's step is slow. Read when a
  /// document opens.
  static int workerLimit = 100000;

  /// The shortest time between two lines of one kind, in microseconds.
  static const int every = 10000000;

  /// Lines over all kinds before the pace of one every [every].
  static const int burst = 6;

  /// Tests: the clock, in microseconds. Not seen by a worker on an
  /// isolate, which reads the real one.
  @visibleForTesting
  static int Function()? debugClock;

  static final Stopwatch _watch = Stopwatch()..start();
  static final Map<String, _Kind> _kinds = {};
  static int _tokens = burst;
  static int _filledAt = 0;

  /// Whether lines go anywhere.
  static bool get on => sink != null;

  /// The clock, in microseconds from an arbitrary start.
  @internal
  static int now() => debugClock?.call() ?? _watch.elapsedMicroseconds;

  /// The start of a piece of work for [slow]; -1 (and no clock read)
  /// while there is no sink.
  @internal
  static int start() => sink == null ? -1 : now();

  /// Writes `editor slow` when the work begun at [started] (from [start])
  /// took [limit] or longer ([uiLimit] when null). [attrs] is called only
  /// then.
  @internal
  static void slow(
    String what,
    int started,
    Map<String, String> Function() attrs, {
    int? limit,
  }) {
    if (started < 0 || sink == null) return;
    final end = now();
    final took = end - started;
    if (took < (limit ?? uiLimit)) return;
    _write(CodeLogLevel.warn, 'editor slow', what, took, end, attrs);
  }

  /// Writes a worker's slow step, timed where it ran.
  @internal
  static void worked(
    String what,
    int micros,
    Map<String, String> Function() attrs,
  ) {
    if (sink == null) return;
    _write(CodeLogLevel.info, 'editor slow', what, micros, now(), attrs);
  }

  /// Writes the odd thing [message]; [attrs] is called only when a line
  /// is written.
  @internal
  static void odd(String message, Map<String, String> Function() attrs) {
    if (sink == null) return;
    _write(CodeLogLevel.warn, message, null, -1, now(), attrs);
  }

  static void _write(
    CodeLogLevel level,
    String message,
    String? what,
    int micros,
    int at,
    Map<String, String> Function() attrs,
  ) {
    final kind = _kinds['$message $what'] ??= _Kind();
    final refill = (at - _filledAt) ~/ every;
    if (refill > 0) {
      _tokens = _tokens + refill > burst ? burst : _tokens + refill;
      _filledAt += refill * every;
    }
    final due = kind.last == null || at - kind.last! >= every;
    if (!due || _tokens == 0) {
      kind.held++;
      if (micros > kind.worst) kind.worst = micros;
      return;
    }
    _tokens--;
    final line = CodeLogLine(level, message, {
      'what': ?what,
      if (micros >= 0) 'ms': _ms(micros),
      ...attrs(),
      if (kind.held > 0) 'more': '${kind.held}',
      if (kind.held > 0 && kind.worst >= 0) 'worstMs': _ms(kind.worst),
    });
    kind
      ..last = at
      ..held = 0
      ..worst = -1;
    sink?.call(line);
  }

  static String _ms(int micros) => '${(micros + 500) ~/ 1000}';

  /// Tests: no sink, the real clock, the limits as shipped, nothing held.
  @visibleForTesting
  static void debugReset() {
    sink = null;
    debugClock = null;
    uiLimit = 16000;
    workerLimit = 100000;
    _kinds.clear();
    _tokens = burst;
    _filledAt = 0;
  }
}

final class _Kind {
  int? last;
  int held = 0;
  int worst = -1;
}
