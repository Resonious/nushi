import 'package:meta/meta.dart';

import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/highlight/highlight_job.dart';
import 'package:sumi/src/highlight/syntax_engine.dart';
import 'package:sumi/src/log/code_log.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/work/cells_job.dart';
import 'package:sumi/src/work/executor.dart';
import 'package:sumi/src/work/fold_job.dart';
import 'package:sumi/src/work/job_failure.dart';
import 'package:sumi/src/work/messages.dart';
import 'package:sumi/src/work/worker_pool.dart';

/// Internal: a built-in job inside a [DocWorker], sharing its document
/// copy.
abstract interface class DocJob {
  /// The document arrived.
  void init(CodeDocument doc, int version, DocSettings settings);

  /// The document changed to [after] at [version].
  void changed(ChangeSet changes, CodeDocument after, int version);

  /// New settings.
  void settings(DocSettings settings);

  /// The lines in view.
  void hint(int firstLine, int lastLine);

  /// Units used (0 when idle); results through [post].
  int step(int budget, void Function(Object result) post);
}

/// A document's worker settings. [syntax] is a top-level or static
/// function, compared by identity: a new one rebuilds the highlight engine
/// in `settings()`, with no new DocInit.
@immutable
final class DocSettings {
  /// The settings.
  const new({this.tabSize = 4, this.language, this.syntax, this.reportOver});

  /// Tab stops in cells.
  final int tabSize;

  /// The language id.
  final String? language;

  /// Builds the highlight engine; null: no highlighting.
  final SyntaxFactory? syntax;

  /// Microseconds from which the worker posts a `WorkReport` for a step
  /// or a message; null: the worker reads no clock (`CodeLog`).
  final int? reportOver;

  @override
  bool operator ==(Object other) =>
      other is DocSettings &&
      other.tabSize == tabSize &&
      other.language == language &&
      other.reportOver == reportOver &&
      identical(other.syntax, syntax);

  @override
  int get hashCode => Object.hash(tabSize, language, syntax, reportOver);
}

/// One worker per document (A.11.2), internal. Holds its own
/// `CodeDocument` built from the raw text once (`DocInit`), then kept in
/// step by `DocChange` messages. Runs three built-in jobs and no host job:
/// cells, the fold scan (at init, on `DocScanNow`, and on a tab size or
/// language change) and highlighting (`HighlightJob`). Each `step` gives
/// the budget to the first job with pending work, in this order:
/// highlighting's view window, cells for the hinted range, cells for the
/// rest, the fold scan, highlighting's whole pass. A job that throws is
/// dropped for that document and its error posted once as a
/// [JobFailure], which the executor reports on `onError`; the other jobs
/// go on. `DocScanNow` is also the typing pause for highlighting: both
/// its steps run again (B.7.2). With `DocSettings.reportOver` set, a
/// message or a step that took that long is posted as a `WorkReport`.
final class DocWorker implements Deferrable {
  /// A worker waiting for its `DocInit`.
  new();

  /// What `Executor.start` takes: a static function building one.
  static Worker create() => DocWorker();

  final HighlightJob _highlight = HighlightJob();
  final CellsJob _cells = CellsJob();
  final FoldJob _fold = FoldJob();
  final Set<DocJob> _dropped = {};
  final List<JobFailure> _failures = [];
  final List<WorkReport> _reports = [];
  CodeDocument? _doc;
  int? _reportOver;

  List<DocJob> get _jobs => [_highlight, _cells, _fold];

  @override
  void receive(Object message) {
    if (message is DocInit) {
      _reportOver = message.settings.reportOver;
      final started = _start();
      final doc = _doc = CodeDocument.fromRaw(message.raw);
      _each((job) => job.init(doc, message.version, message.settings));
      _report('worker read', started, 0);
      return;
    }
    final doc = _doc;
    if (doc == null) {
      throw StateError('DocWorker: ${message.runtimeType} before DocInit');
    }
    switch (message) {
      case DocChange(:final version, :final changes):
        final started = _start();
        final after = _doc = changes.apply(doc);
        _each((job) => job.changed(changes, after, version));
        _report('worker change', started, 0);
      case DocHint(:final firstLine, :final lastLine):
        _each((job) => job.hint(firstLine, lastLine));
      case DocSettingsChange(:final settings):
        _reportOver = settings.reportOver;
        _each((job) => job.settings(settings));
      case DocScanNow():
        _guard(_fold, _fold.request);
        _guard(_highlight, _highlight.pause);
      default:
        throw ArgumentError.value(message, 'message', 'not a worker message');
    }
  }

  @override
  bool step(int budget, void Function(Object result) post) {
    _failures
      ..forEach(post)
      ..clear();
    _reports
      ..forEach(post)
      ..clear();
    final job = _nextJob();
    if (job != null) {
      final what = _name(job);
      final started = _start();
      _guard(job, () {
        final used = job.step(budget, post);
        // A whole highlight pass is one indivisible engine call, bounded
        // by B.7.2's sizes instead (EX2).
        if (!identical(job, _highlight)) _countStep(used);
        _report(what, started, used);
      });
      _failures
        ..forEach(post)
        ..clear();
      _reports
        ..forEach(post)
        ..clear();
    }
    return _nextJob() != null;
  }

  @override
  bool get deferrable =>
      _failures.isEmpty &&
      _reports.isEmpty &&
      identical(_nextJob(), _highlight) &&
      !_highlight.hasWindow;

  /// The worker's own document copy (EX5).
  @visibleForTesting
  CodeDocument get debugDoc => _doc!;

  DocJob? _nextJob() {
    if (_live(_highlight) && _highlight.hasWindow) return _highlight;
    if (_live(_cells) && _cells.hasWork) return _cells;
    if (_live(_fold) && _fold.hasWork) return _fold;
    if (_live(_highlight) && _highlight.hasWhole) return _highlight;
    return null;
  }

  bool _live(DocJob job) => !_dropped.contains(job);

  /// The step [job] is about to run, as a `WorkReport` names it.
  String _name(DocJob job) => identical(job, _cells)
      ? 'worker cells'
      : identical(job, _fold)
      ? 'worker fold scan'
      : _highlight.hasWindow
      ? 'worker highlight view'
      : 'worker highlight all';

  int _start() => _reportOver == null ? -1 : CodeLog.now();

  /// Holds a report of [what], begun at [started], when it took
  /// `reportOver` or longer; the next step posts it.
  void _report(String what, int started, int spent) {
    final over = _reportOver;
    final doc = _doc;
    if (over == null || started < 0 || doc == null) return;
    final took = CodeLog.now() - started;
    if (took < over) return;
    _reports.add(WorkReport(what, took, spent, doc.lineCount, doc.length));
  }

  void _each(void Function(DocJob job) call) {
    for (final job in _jobs) {
      _guard(job, () => call(job));
    }
  }

  void _guard(DocJob job, void Function() call) {
    if (!_live(job)) return;
    try {
      call();
    } on Object catch (e, s) {
      _dropped.add(job);
      _failures.add(JobFailure(e, s));
    }
  }

  static void _countStep(int used) {
    // CoreStats is for tests only; counting is its one use here.
    // ignore: invalid_use_of_visible_for_testing_member
    if (used > CoreStats.workerUnitsPerStepMax) {
      // ignore: invalid_use_of_visible_for_testing_member, as above.
      CoreStats.workerUnitsPerStepMax = used;
    }
  }
}
