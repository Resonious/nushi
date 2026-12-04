import 'dart:async';
import 'dart:collection';

import 'package:meta/meta.dart';
import 'package:sumi/src/change/change_log.dart';
import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/change/line_table.dart';
import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/display/row_index.dart';
import 'package:sumi/src/display/wrap_metrics.dart';
import 'package:sumi/src/fold/fold_range.dart';
import 'package:sumi/src/fold/fold_source.dart';
import 'package:sumi/src/fold/fold_state.dart';
import 'package:sumi/src/fold/kept_fold.dart';
import 'package:sumi/src/highlight/syntax_engine.dart';
import 'package:sumi/src/log/code_log.dart';
import 'package:sumi/src/state/commands.dart';
import 'package:sumi/src/state/disk_change.dart';
import 'package:sumi/src/state/history.dart';
import 'package:sumi/src/state/indent.dart';
import 'package:sumi/src/state/model_folds.dart' as folding;
import 'package:sumi/src/state/model_results.dart';
import 'package:sumi/src/state/model_types.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/splice_log.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/pos.dart';
import 'package:sumi/src/words/word_breaker.dart';
import 'package:sumi/src/work/doc_worker.dart';
import 'package:sumi/src/work/executor.dart';
import 'package:sumi/src/work/messages.dart';
import 'package:sumi/src/work/platform_executor.dart';

export 'package:sumi/src/state/model_types.dart';

/// State, history, folds, rows and the worker of one document (A.13).
/// Part B's `CodeTextController` wraps it one to one and reaches it through
/// `src/`; no host holds a model. Members marked `@internal` are for Part B
/// only. Pure Dart, so S1 tests it without Flutter.
///
/// Orchestration on every [dispatch]: map composing and selection,
/// `FoldState.map`, then `revealing` on the new selection,
/// `RowIndex.applySplices` and `applyFolds`, every registered [LineTable]
/// shifted, `History.record`, `ChangeLog.add`, the worker's `DocChange`,
/// the clean flag, listeners. One transaction notifies once. A worker
/// result never lands while `dispatch` is on the stack: it is queued and
/// handled after the listeners. A result for an older version is mapped
/// through the change log, or dropped and asked for again when the log no
/// longer reaches it (A.11.3).
///
/// While an input method composes, nothing goes to the worker: the
/// composition's changes are composed and sent as one `DocChange` by the
/// transaction that ends it, and a fold scan asked meanwhile waits for it
/// (B.7.2, B-D14).
///
/// A fold change never leaves the caret hidden: a fold that would hide a
/// selection end moves the caret to its header's end, in the fold's one
/// update (then `selectionChanged` and `before` differs from `after`).
final class CodeModel {
  /// A model of [raw] with [options]; [executor] null takes
  /// `platformExecutor()` (`debugDefaultExecutor` in tests); the caret at
  /// [caret], else at 0. Sends the raw text to its worker once.
  new(
    String raw, {
    CodeModelOptions options = const CodeModelOptions(),
    Executor? executor,
    CodePos? caret,
  }) : readOnly = options.readOnly,
       _tabSize = _checkTabSize(options.tabSize),
       words = options.words,
       _language = options.language,
       _syntax = options.syntax,
       _autoIndent = options.indent == null,
       _history = History(capBytes: options.historyCapBytes),
       _sources = List.unmodifiable(options.foldSources),
       _ranges = ModelRanges(options.foldSources.length) {
    final started = CodeLog.start();
    final doc = CodeDocument.fromRaw(raw);
    final at = caret == null ? 0 : doc.offsetAt(caret);
    _state = CodeState(doc: doc, selection: CodeSelection.caret(at));
    _saved = doc;
    if (options.folds.isNotEmpty) {
      _folds = _folds.restore(options.folds, doc, FoldRanges.none);
    }
    indent = options.indent ?? IndentUnit.detect(doc, tabSize: _tabSize);
    _rows = RowIndex(doc, WrapMetrics.unmeasured, tabSize: _tabSize);
    _columns = LineTable(doc.lineCount, _continuation);
    _tables.add(_columns);
    _executor = executor ?? platformExecutor();
    _worker = _executor.start(
      DocWorker.create,
      _onResult,
      // A job's throw goes to the zone (A.11.2): tests fail on it and the
      // app's zone logs it. The log's own line says what document it was.
      onError: (e, s) {
        CodeLog.odd('editor worker failed', _shape);
        Zone.current.handleUncaughtError(e, s);
      },
    )..send(DocInit(0, raw, _settings));
    _askHosts();
    CodeLog.slow('open', started, _shape);
  }

  /// The document in numbers, for a log line: never its text.
  Map<String, String> _shape() => {
    'lines': '${doc.lineCount}',
    'chars': '${doc.length}',
    'lang': ?_language,
  };

  /// [_shape] for Part B's lines (layout, paint, the input method).
  @internal
  Map<String, String> get logShape => _shape();

  late final Executor _executor;

  /// Tests: the executor the model's worker runs on (B.13: a
  /// `SlicedExecutor` on the web).
  @visibleForTesting
  Executor get debugExecutor => _executor;

  /// An indent column for a line the last scan has not seen.
  static const int _continuation = 0xFFFE;

  late CodeState _state;
  late CodeDocument _saved;
  late final RowIndex _rows;
  late final LineTable<int> _columns;
  late final WorkerHandle _worker;
  int _tabSize;
  String? _language;
  SyntaxFactory? _syntax;
  final bool _autoIndent;
  final History _history;
  final ChangeLog _changes = ChangeLog();
  final SpliceLog _splices = SpliceLog();
  final List<LineTable<Object?>> _tables = [];
  final List<void Function(CodeUpdate update)> _listeners = [];
  final Queue<Object> _inbox = Queue();
  FoldState _folds = FoldState.empty;
  List<FoldSource> _sources;
  final ModelRanges _ranges;
  int _generation = 0;
  int _hostsAsked = -1;
  int _depth = 0;
  bool _disposed = false;
  CodeDocument? _cleanDoc;
  bool _clean = true;

  /// An open composition's changes, not yet sent to the worker: it gets
  /// the composition as one change at its end (B.7.2, B-D14).
  ChangeSet? _held;

  /// Whether a fold scan was asked while composing.
  bool _scanHeld = false;

  DocSettings get _settings => DocSettings(
    tabSize: _tabSize,
    language: _language,
    syntax: _syntax,
    reportOver: CodeLog.on ? CodeLog.workerLimit : null,
  );

  /// The current state.
  CodeState get state => _state;

  /// `state.doc`.
  CodeDocument get doc => _state.doc;

  /// `state.selection`.
  CodeSelection get selection => _state.selection;

  /// `state.version`.
  int get version => _state.version;

  /// Whether document changes are refused. Live: text, selection, folds,
  /// rows and history are kept when it flips (save contract R7).
  bool readOnly;

  /// The indent unit commands use.
  late IndentUnit indent;

  /// Tab stops in cells; display only: no text, no history. A change
  /// re-estimates rows and asks the worker for cells and a fold scan.
  int get tabSize => _tabSize;

  set tabSize(int value) {
    if (_checkTabSize(value) == _tabSize) return;
    _tabSize = value;
    _rows.setTabSize(value);
    _worker.send(DocSettingsChange(_settings));
  }

  static int _checkTabSize(int value) =>
      RangeError.checkValueInInterval(value, 1, 0xFFFF, 'tabSize');

  /// The word breaker the controller's word commands use
  /// (`CodeModelOptions.words`).
  @internal
  final WordBreaker words;

  /// The language id; a change picks the profile and rescans.
  String? get language => _language;

  set language(String? value) {
    if (value == _language) return;
    _language = value;
    _worker.send(DocSettingsChange(_settings));
  }

  /// Builds the highlight engine in the worker; null: no highlighting. A
  /// change reaches the worker as new settings, never a new text (EX7,
  /// B-API-12).
  SyntaxFactory? get syntax => _syntax;

  set syntax(SyntaxFactory? value) {
    if (identical(value, _syntax)) return;
    _syntax = value;
    _worker.send(DocSettingsChange(_settings));
  }

  /// Where the worker's `SpansResult`s go, in arrival order and never
  /// while a dispatch is on the stack: Part B's highlight scheduler, which
  /// maps or drops a result for an older version itself (B.7.2). Null
  /// drops them.
  @internal
  void Function(SpansResult result)? onSpans;

  /// Told after a fold scan's or the cells' result lands: what they
  /// change (indent columns, fold ranges, rows' cells) notifies no
  /// listener, so Part B's controller marks its view from here. Null
  /// tells nobody.
  @internal
  void Function()? onLanded;

  /// Applies [tr]; false (and nothing changes) when read-only and it
  /// changes the document, or when it is stale (`tr.before` is not
  /// [state]). Throws ArgumentError for a document change with event
  /// `external`, `undo` or `redo`: only [applyExternal], [replaceAll],
  /// [undo] and [redo] make those, since history treats them apart.
  bool dispatch(Transaction tr) {
    if (tr.docChanged &&
        (tr.event == EditEvent.external ||
            tr.event == EditEvent.undo ||
            tr.event == EditEvent.redo)) {
      throw ArgumentError.value(tr.event, 'tr.event', 'not for dispatch');
    }
    if (_disposed) return false;
    if (!identical(tr.before, _state)) {
      CodeLog.odd(
        'editor refused a stale edit',
        () => {'event': tr.event.name, ..._shape()},
      );
      return false;
    }
    if (readOnly && tr.docChanged) return false;
    _apply(tr);
    return true;
  }

  /// Runs [command] on the state and dispatches its transaction; false
  /// when it gives none or the dispatch is refused.
  bool run(Command command) {
    final tr = command(_state);
    return tr != null && dispatch(tr);
  }

  /// One external transaction (event `external`, not undoable); throws
  /// StateError while composing.
  void applyExternal(
    List<LineEdit> edits, {
    ExternalHistory history = ExternalHistory.keepMapped,
  }) {
    _refuseComposing();
    _external(changesOfEdits(doc, edits), history);
  }

  /// A clean change from disk, in either mode (the one path for it,
  /// A-D16): equal leading and trailing lines, compared by text without
  /// terminators, are trimmed; the middle becomes one [LineEdit]; a line
  /// outside the middle whose only change is its terminator becomes an
  /// ending-only change. Applied as one external transaction with
  /// [history]. O(lines) compares (CoreStats.linesCompared), no line diff.
  /// Throws StateError while composing.
  void replaceAll(
    String raw, {
    ExternalHistory history = ExternalHistory.keepMapped,
  }) {
    _refuseComposing();
    _external(rereadChanges(doc, raw), history);
    if (_autoIndent) indent = IndentUnit.detect(doc, tabSize: _tabSize);
  }

  /// Whether there is a step to undo.
  bool get canUndo => _history.canUndo;

  /// Whether there is a step to redo.
  bool get canRedo => _history.canRedo;

  /// Undoes one step; false when none or read-only or composing.
  bool undo() => _step(_history.undo);

  /// Redoes one step; false when none or read-only or composing.
  bool redo() => _step(_history.redo);

  bool _step(Transaction? Function(CodeState state) make) {
    if (_disposed || readOnly) return false;
    final tr = make(_state);
    if (tr == null) return false;
    _apply(tr);
    return true;
  }

  /// Ends the open typing group.
  void breakUndoGroup() => _history.breakGroup();

  /// Content equal to the saved snapshot (save contract D1). A document
  /// found equal becomes the snapshot, so later compares share its tree
  /// and stay within depth + 2 leaves (D2, K6), also after an undo that
  /// left the tree another shape than the saved one's.
  bool get isClean {
    final d = doc;
    if (!identical(_cleanDoc, d)) {
      _clean = d.sameText(_saved);
      if (_clean) _saved = d;
      _cleanDoc = d;
    }
    return _clean;
  }

  /// Takes [written] as the saved snapshot and breaks the typing group.
  void markSaved(CodeDocument written) {
    _saved = written;
    _cleanDoc = null;
    _history.breakGroup();
  }

  /// `state.isComposing`.
  bool get isComposing => _state.isComposing;

  /// What is folded.
  FoldState get folds => _folds;

  /// The foldable ranges of the last scan, mapped to this version.
  FoldRanges get foldRanges => _ranges.ranges;

  /// Folds the innermost range holding [line] not folded yet (again: the
  /// next one out).
  bool fold(int line) {
    final r = foldTarget(line);
    return r != null && _setFolds(_folds.fold(r, doc));
  }

  /// Folds each of [ranges] (a line move puts back the blocks it moved),
  /// with one fold-only update.
  @internal
  bool refold(Iterable<FoldRange> ranges) {
    var next = _folds;
    for (final r in ranges) {
      next = next.fold(r, doc);
    }
    return _setFolds(next);
  }

  /// Opens the fold whose header is [line], else the innermost folded
  /// block hiding it.
  bool unfold(int line) {
    final header = unfoldTarget(line);
    return header != null && _setFolds(_folds.unfold(header));
  }

  /// The range [fold] folds for [line], or null when it does nothing.
  /// O(log Rf + log F) a range it steps out of.
  FoldRange? foldTarget(int line) =>
      folding.foldTarget(_ranges.ranges, _folds, line);

  /// The header [unfold] opens for [line], or null when it does nothing.
  /// O(log F).
  int? unfoldTarget(int line) => folding.unfoldTarget(_folds, line);

  /// A chevron or chip press: unfolds a folded header, else folds the
  /// range starting at [header].
  bool toggleFold(int header) {
    if (_folds.at(header) != null) return _setFolds(_folds.unfold(header));
    final r = _ranges.ranges.startingAt(header);
    return r != null && _setFolds(_folds.fold(r, doc));
  }

  /// Folds every range, nested ones too.
  void foldAll() => _setFolds(_folds.foldAll(_ranges.ranges, doc));

  /// Opens every fold.
  void unfoldAll() {
    if (!_folds.isEmpty) _setFolds(_folds.unfoldAll());
  }

  /// Fold sources besides the built-in scanner.
  List<FoldSource> get foldSources => _sources;

  /// Replacing the list drops results still due from the old one.
  set foldSources(List<FoldSource> value) {
    _sources = List.unmodifiable(value);
    _generation++;
    _hostsAsked = -1;
    _ranges.replaceSources(value.length);
    _askHosts();
  }

  /// `folds.kept`: what the app keeps across a relaunch.
  List<KeptFold> get keptFolds => _folds.kept;

  /// May be called at any time: applied at once when a scan of the current
  /// version has landed, else held in `folds.pending` and applied inside
  /// the first FoldScanResult's handling. A later call replaces a pending
  /// list.
  void restoreFolds(List<KeptFold> kept) {
    if (_ranges.scannedVersion == version) {
      _setFolds(_folds.restore(kept, doc, _ranges.ranges));
    } else {
      // Pending: nothing shows until a scan applies it, so no update.
      _folds = _folds.restore(kept, doc, FoldRanges.none);
    }
  }

  /// The row index; read-only use by Part B, its mutators src-only.
  @internal
  RowIndex get rows => _rows;

  /// The view's measured metrics: `RowIndex.setMetrics`. Until the first
  /// call the index runs on `WrapMetrics.unmeasured`.
  @internal
  void setWrapMetrics(WrapMetrics metrics) => _rows.setMetrics(metrics);

  /// Adds a side table that every dispatch shifts by its splices (A.3.2).
  /// Its line count must equal the document's.
  @internal
  void registerTable(LineTable<Object?> table) {
    if (table.lineCount != doc.lineCount) {
      throw ArgumentError.value(table, 'table', 'not one entry a line');
    }
    _tables.add(table);
  }

  /// Indent columns per line from the last scan (0xFFFF blank, 0xFFFE
  /// continuation), a [LineTable] shifted by every splice, new lines
  /// 0xFFFE until the next scan.
  @internal
  int indentColumn(int line) => _columns[line];

  /// Asks the worker for a fold scan of the current version; while
  /// composing, once the composition ends.
  void scanFolds() {
    if (_disposed) return;
    if (isComposing) {
      _scanHeld = true;
      return;
    }
    _worker.send(DocScanNow(version));
    _askHosts();
  }

  /// The lines in view, for the worker's view-window work.
  @internal
  void hint(int firstLine, int lastLine) {
    if (!_disposed) _worker.send(DocHint(firstLine, lastLine));
  }

  /// Changes from [version] to the current one; null when older than the
  /// change log keeps.
  ChangeSet? changesSince(int version) => version == this.version
      ? ChangeSet.empty(doc.length)
      : _changes.since(version);

  /// Called after every applied transaction and every fold-only update, in
  /// order.
  void addListener(void Function(CodeUpdate update) listener) =>
      _listeners.add(listener);

  /// Removes [listener].
  void removeListener(void Function(CodeUpdate update) listener) =>
      _listeners.remove(listener);

  /// Stops the worker; later results and host fold results are dropped.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _worker.stop();
    _listeners.clear();
    _inbox.clear();
  }

  void _refuseComposing() {
    if (isComposing) {
      throw StateError('CodeModel: a change from outside while composing');
    }
  }

  void _external(ChangeSet changes, ExternalHistory history) {
    if (_disposed) return;
    if (changes.isEmpty) {
      // Nothing moves, but history still takes the change's rule: Use
      // theirs clears it even when the disk holds the same text.
      _history.external(changes, history);
      return;
    }
    _apply(
      _state.update(
        changes: changes,
        event: EditEvent.external,
        addToHistory: false,
      ),
      history: history,
    );
  }

  /// The orchestration of the class comment, for an accepted [tr].
  void _apply(Transaction tr, {ExternalHistory? history}) {
    final started = CodeLog.start();
    _depth++;
    try {
      if (tr.event != EditEvent.external && _folds.count > 0) {
        _openUnderBreaks(tr);
      }
      final before = _state;
      final after = tr.after;
      final changed = tr.docChanged;
      final splices = changed ? tr.changes.splices(before.doc) : null;
      _state = after;
      if (splices != null && splices.list.isNotEmpty) {
        _rows.applySplices(splices, after.doc);
      }
      // Each fold step goes to the index on its own, so the index reads
      // only the lines that step changed (FoldState.change).
      var folds = _folds;
      if (changed) {
        final mapped = folds.map(
          tr.changes,
          before.doc,
          after.doc,
          external: tr.event == EditEvent.external,
        );
        if (!identical(mapped, folds)) _rows.applyFolds(folds, mapped);
        folds = mapped;
      }
      if (changed || after.selection != before.selection) {
        final shown = folds.revealing(after.selection, after.doc);
        if (!identical(shown, folds)) _rows.applyFolds(folds, shown);
        folds = shown;
      }
      final foldsChanged = !identical(folds, _folds);
      _folds = folds;
      if (splices != null) {
        _ranges.map(splices, after.version);
        for (final t in _tables) {
          t.applySplices(splices);
        }
      }
      _history.record(tr);
      if (history != null) _history.external(tr.changes, history);
      if (splices != null) {
        _changes.add(after.version, tr.changes);
        _splices.add(after.version, splices);
      }
      _toWorker(splices == null ? null : tr.changes, after);
      _notify(
        CodeUpdate(
          before: before,
          after: after,
          changes: tr.changes,
          splices: splices ?? LineSplices.none,
          event: tr.event,
          selectionChanged: after.selection != before.selection,
          foldsChanged: foldsChanged,
          scrollIntoView: tr.scrollIntoView,
        ),
      );
    } finally {
      _depth--;
    }
    CodeLog.slow('edit', started, () => {'event': tr.event.name, ..._shape()});
    _drain();
  }

  /// A.8.5, B-D9: a fold whose header an own edit adds a line under opens
  /// first, in a fold-only update of its own, so no line is ever added
  /// inside a hidden range unseen. Opening hides nothing, so the state,
  /// and with it [tr], stays current.
  void _openUnderBreaks(Transaction tr) {
    final headers = folding.headersUnderBreaks(_folds, doc, tr.changes);
    for (final header in headers.toList()) {
      _setFolds(_folds.unfold(header));
    }
  }

  /// Sends [changes] (null: none) taking the worker to [after], or holds
  /// them while [after] composes; the transaction that ends a composition
  /// sends what was held as one change, then a fold scan asked meanwhile
  /// unless that transaction changed the text (whose typing pause asks
  /// again).
  void _toWorker(ChangeSet? changes, CodeState after) {
    if (changes != null) {
      final held = _held;
      _held = held == null ? changes : held.compose(changes);
    }
    if (after.isComposing) return;
    final pending = _held;
    if (pending != null) {
      _held = null;
      _worker.send(DocChange(after.version, pending));
    }
    if (_scanHeld) {
      _scanHeld = false;
      if (changes == null) scanFolds();
    }
  }

  /// Takes [next] as the folds, moving a caret it would hide to the
  /// hiding header's end in the same update; notifies once. False when
  /// unchanged.
  bool _setFolds(FoldState next) {
    if (identical(next, _folds)) return false;
    final started = CodeLog.start();
    final before = _state;
    final r = selection.primary;
    final block =
        next.hiding(doc.lineAt(r.head)) ?? next.hiding(doc.lineAt(r.anchor));
    if (block != null) {
      final tr = _state.update(
        selection: CodeSelection.caret(doc.lineEnd(block.header)),
        event: EditEvent.select,
      );
      _history.record(tr);
      _state = tr.after;
    }
    _depth++;
    try {
      _rows.applyFolds(_folds, next);
      _folds = next;
      _notify(
        CodeUpdate(
          before: before,
          after: _state,
          changes: ChangeSet.empty(doc.length),
          splices: LineSplices.none,
          event: EditEvent.api,
          selectionChanged: block != null,
          foldsChanged: true,
        ),
      );
    } finally {
      _depth--;
    }
    CodeLog.slow(
      'fold',
      started,
      () => {'folded': '${_folds.count}', ..._shape()},
    );
    _drain();
    return true;
  }

  void _notify(CodeUpdate update) {
    for (final listener in List.of(_listeners)) {
      listener(update);
    }
  }

  void _onResult(Object result) {
    if (_disposed) return;
    _inbox.add(result);
    _drain();
  }

  /// Handles queued results unless a dispatch or a result is on the stack.
  void _drain() {
    if (_depth > 0) return;
    _depth++;
    try {
      while (_inbox.isNotEmpty && !_disposed) {
        _handle(_inbox.removeFirst());
      }
    } finally {
      _depth--;
    }
  }

  void _handle(Object result) {
    if (result is WorkReport) {
      return CodeLog.worked(
        result.what,
        result.micros,
        () => {
          'spent': '${result.spent}',
          'lines': '${result.lines}',
          'chars': '${result.chars}',
          'lang': ?_language,
        },
      );
    }
    final started = CodeLog.start();
    _land(result);
    CodeLog.slow(
      switch (result) {
        FoldScanResult() => 'fold scan landing',
        CellsResult() => 'cells landing',
        _ => 'highlight landing',
      },
      started,
      _shape,
    );
  }

  void _land(Object result) {
    switch (result) {
      case FoldScanResult():
        final hops = _splices.since(result.version);
        if (hops == null) return scanFolds();
        _columns.replaceAll(result.indentColumns);
        hops.forEach(_columns.applySplices);
        _ranges.scanned(rangesOfScan(result, hops), result.version);
        // A header an edit since the scan replaced is not the scan's to
        // open (A.8.5: typing on a folded header keeps it); a scan of the
        // current version decides it.
        var rescan = false;
        final next = _folds.check(
          _ranges.ranges,
          doc,
          unseen: hops.isEmpty
              ? null
              : (header) {
                  final unseen = unmapLineThrough(hops, header) < 0;
                  rescan |= unseen;
                  return unseen;
                },
        );
        if (!folding.sameFolds(next, _folds)) _setFolds(next);
        if (rescan) scanFolds();
        onLanded?.call();
      case CellsResult():
        final hops = _splices.since(result.version);
        if (hops == null) return;
        setCellsThrough(_rows, result, hops);
        onLanded?.call();
      case SpansResult():
        onSpans?.call(result);
    }
  }

  /// Asks each host source for the current version's ranges, once a
  /// version.
  void _askHosts() {
    if (_hostsAsked == version) return;
    _hostsAsked = version;
    final asked = version;
    final generation = _generation;
    final d = doc;
    for (var i = 0; i < _sources.length; i++) {
      final index = i;
      unawaited(
        _sources[i].rangesFor(d, asked).then((list) {
          if (_disposed || generation != _generation) return;
          final hops = _splices.since(asked);
          if (hops == null) return;
          _ranges.hosted(index, rangesOfHost(list, asked, d.lineCount, hops));
        }, onError: (Object _) {}),
      );
    }
  }
}
