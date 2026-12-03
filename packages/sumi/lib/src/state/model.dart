// Freeze stubs (stage S1): the lane building this file uses every
// parameter and removes this line.
// ignore_for_file: avoid_unused_constructor_parameters

import 'package:meta/meta.dart';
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
import 'package:sumi/src/state/commands.dart';
import 'package:sumi/src/state/history.dart';
import 'package:sumi/src/state/indent.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/pos.dart';
import 'package:sumi/src/words/script_words.dart';
import 'package:sumi/src/words/word_breaker.dart';
import 'package:sumi/src/work/executor.dart';

/// A raw line-level edit from outside (a disk change), in the current
/// document's lines: lines [fromLine, toLine) become [rawLines], each with
/// its terminator (only a line that becomes the document's last may lack
/// one).
typedef LineEdit = ({int fromLine, int toLine, List<String> rawLines});

/// What one transaction, or one fold change, did, for listeners. A
/// fold-only update (a fold action, Fold all, or a scan's `check` that
/// opened or re-anchored folds) has empty changes, before == after and
/// [foldsChanged] true.
@immutable
final class CodeUpdate {
  /// Every field given; built by [CodeModel]. Internal.
  @internal
  const new({
    required this.before,
    required this.after,
    required this.changes,
    required this.splices,
    required this.event,
    required this.selectionChanged,
    required this.foldsChanged,
  });

  /// The state before.
  final CodeState before;

  /// The state after.
  final CodeState after;

  /// The document changes; empty for a selection or fold update.
  final ChangeSet changes;

  /// The changes' line splices on [before]'s document.
  final LineSplices splices;

  /// What made it.
  final EditEvent event;

  /// Whether the document changed.
  bool get docChanged => !changes.isEmpty;

  /// Whether the selection changed.
  final bool selectionChanged;

  /// Whether the folds changed.
  final bool foldsChanged;

  /// `splices.firstLine`: where find re-searches and marks re-map from.
  int get firstLine => splices.firstLine;

  /// `after.version`.
  int get version => after.version;
}

/// Options fixed at creation.
@immutable
final class CodeModelOptions {
  /// The options; every one has a default.
  const new({
    this.readOnly = false,
    this.indent,
    this.tabSize = 4,
    this.language,
    this.syntax,
    this.words = const ScriptWords(),
    this.historyCapBytes = 32 << 20,
    this.foldSources = const [],
    this.folds = const [],
  });

  /// Whether the model starts read-only.
  final bool readOnly;

  /// The indent unit; null: `IndentUnit.detect(doc, tabSize:)` on the
  /// opening text and on each new base.
  final IndentUnit? indent;

  /// Tab stops in cells.
  final int tabSize;

  /// The app's language id (highlight.js keys), for profiles and
  /// highlighting.
  final String? language;

  /// Builds the highlight engine in the worker; null: no highlighting.
  final SyntaxFactory? syntax;

  /// Word edges for word moves and deletes.
  final WordBreaker words;

  /// The undo history's byte cap.
  final int historyCapBytes;

  /// Fold sources besides the built-in scanner.
  final List<FoldSource> foldSources;

  /// Kept folds to restore, held until the first scan lands
  /// ([CodeModel.restoreFolds]).
  final List<KeptFold> folds;
}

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
final class CodeModel {
  /// A model of [raw] with [options]; [executor] null takes
  /// `platformExecutor()` (`debugDefaultExecutor` in tests); the caret at
  /// [caret], else at 0. Sends the raw text to its worker once.
  new(
    String raw, {
    CodeModelOptions options = const CodeModelOptions(),
    Executor? executor,
    CodePos? caret,
  }) {
    throw UnimplementedError();
  }

  /// The current state.
  CodeState get state => throw UnimplementedError();

  /// `state.doc`.
  CodeDocument get doc => throw UnimplementedError();

  /// `state.selection`.
  CodeSelection get selection => throw UnimplementedError();

  /// `state.version`.
  int get version => throw UnimplementedError();

  /// Whether document changes are refused.
  bool get readOnly => throw UnimplementedError();

  /// Live: text, selection, folds, rows and history are kept (save
  /// contract R7).
  set readOnly(bool value) => throw UnimplementedError();

  /// The indent unit commands use.
  IndentUnit get indent => throw UnimplementedError();

  set indent(IndentUnit value) => throw UnimplementedError();

  /// Tab stops in cells; display only: no text, no history. A change
  /// re-estimates rows and asks the worker for cells and a fold scan.
  int get tabSize => throw UnimplementedError();

  set tabSize(int value) => throw UnimplementedError();

  /// The language id; a change picks the profile and rescans.
  String? get language => throw UnimplementedError();

  set language(String? value) => throw UnimplementedError();

  /// Applies [tr]; false (and nothing changes) when read-only and it
  /// changes the document, or when it is stale (`tr.before` is not
  /// [state]).
  bool dispatch(Transaction tr) => throw UnimplementedError();

  /// Runs [command] on the state and dispatches its transaction; false
  /// when it gives none or the dispatch is refused.
  bool run(Command command) => throw UnimplementedError();

  /// One external transaction (event `external`, not undoable); throws
  /// StateError while composing.
  void applyExternal(
    List<LineEdit> edits, {
    ExternalHistory history = ExternalHistory.keepMapped,
  }) => throw UnimplementedError();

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
  }) => throw UnimplementedError();

  /// Whether there is a step to undo.
  bool get canUndo => throw UnimplementedError();

  /// Whether there is a step to redo.
  bool get canRedo => throw UnimplementedError();

  /// Undoes one step; false when none or read-only or composing.
  bool undo() => throw UnimplementedError();

  /// Redoes one step; false when none or read-only or composing.
  bool redo() => throw UnimplementedError();

  /// Ends the open typing group.
  void breakUndoGroup() => throw UnimplementedError();

  /// Content equal to the saved snapshot (save contract D1).
  bool get isClean => throw UnimplementedError();

  /// Takes [written] as the saved snapshot and breaks the typing group.
  void markSaved(CodeDocument written) => throw UnimplementedError();

  /// `state.isComposing`.
  bool get isComposing => throw UnimplementedError();

  /// What is folded.
  FoldState get folds => throw UnimplementedError();

  /// The foldable ranges of the last scan, mapped to this version.
  FoldRanges get foldRanges => throw UnimplementedError();

  /// Folds the innermost range holding [line] not folded yet (again: the
  /// next one out).
  bool fold(int line) => throw UnimplementedError();

  /// Opens the fold whose header is [line], else the innermost folded
  /// block holding it.
  bool unfold(int line) => throw UnimplementedError();

  /// A chevron or chip press: unfolds a folded header, else folds the
  /// range starting at [header].
  bool toggleFold(int header) => throw UnimplementedError();

  /// Folds every range, nested ones too.
  void foldAll() => throw UnimplementedError();

  /// Opens every fold.
  void unfoldAll() => throw UnimplementedError();

  /// Fold sources besides the built-in scanner.
  List<FoldSource> get foldSources => throw UnimplementedError();

  /// Replacing the list drops results still due from the old one.
  set foldSources(List<FoldSource> value) => throw UnimplementedError();

  /// `folds.kept`: what the app keeps across a relaunch.
  List<KeptFold> get keptFolds => throw UnimplementedError();

  /// May be called at any time: applied at once when a scan of the current
  /// version has landed, else held in `folds.pending` and applied inside
  /// the first FoldScanResult's handling. A later call replaces a pending
  /// list.
  void restoreFolds(List<KeptFold> kept) => throw UnimplementedError();

  /// The row index; read-only use by Part B, its mutators src-only.
  @internal
  RowIndex get rows => throw UnimplementedError();

  /// The view's measured metrics: `RowIndex.setMetrics`. Until the first
  /// call the index runs on `WrapMetrics.unmeasured`.
  @internal
  void setWrapMetrics(WrapMetrics metrics) => throw UnimplementedError();

  /// Adds a side table that every dispatch shifts by its splices (A.3.2).
  /// Its line count must equal the document's.
  @internal
  void registerTable(LineTable<Object?> table) => throw UnimplementedError();

  /// Indent columns per line from the last scan (0xFFFF blank, 0xFFFE
  /// continuation), a [LineTable] shifted by every splice, new lines
  /// 0xFFFE until the next scan.
  @internal
  int indentColumn(int line) => throw UnimplementedError();

  /// Asks the worker for a fold scan of the current version.
  void scanFolds() => throw UnimplementedError();

  /// The lines in view, for the worker's view-window work.
  @internal
  void hint(int firstLine, int lastLine) => throw UnimplementedError();

  /// Changes from [version] to the current one; null when older than the
  /// change log keeps.
  ChangeSet? changesSince(int version) => throw UnimplementedError();

  /// Called after every applied transaction and every fold-only update, in
  /// order.
  void addListener(void Function(CodeUpdate update) listener) =>
      throw UnimplementedError();

  /// Removes [listener].
  void removeListener(void Function(CodeUpdate update) listener) =>
      throw UnimplementedError();

  /// Stops the worker; later results and host fold results are dropped.
  void dispose() => throw UnimplementedError();
}
