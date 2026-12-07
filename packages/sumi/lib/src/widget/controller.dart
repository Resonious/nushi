import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/fold/fold_range.dart';
import 'package:sumi/src/fold/fold_source.dart';
import 'package:sumi/src/fold/fold_state.dart';
import 'package:sumi/src/fold/kept_fold.dart';
import 'package:sumi/src/highlight/highlight_scheduler.dart';
import 'package:sumi/src/highlight/syntax_engine.dart';
import 'package:sumi/src/input/input_client.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/src/state/commands.dart' as commands;
import 'package:sumi/src/state/history.dart';
import 'package:sumi/src/state/indent.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/pos.dart';
import 'package:sumi/src/widget/clipboard.dart';
import 'package:sumi/src/widget/code_place.dart';
import 'package:sumi/src/widget/view_place.dart';
import 'package:sumi/src/work/executor.dart';
import 'package:sumi/src/work/platform_executor.dart';

/// Everything worth keeping about one open text: the document, selection,
/// history, folds, highlight state and place (B.12.2). It wraps one
/// `CodeModel` and adds what needs Flutter: the clipboard, the view's
/// place, reveal and geometry, the highlight scheduler and listeners. It
/// outlives its widget: one `CodeText` at a time may attach it (a second
/// attach asserts), a widget may detach and attach again without loss,
/// and [dispose] is safe after it went.
///
/// What notifies: a transaction (an edit, a selection change, undo, redo,
/// an external change) and a fold change give [updates] a `CodeUpdate`
/// and notify listeners; setting [readOnly], [tabSize], [indent],
/// [language], [syntax] or [foldSources] notifies listeners only;
/// highlight, cell and indent-column results notify nobody and only mark
/// the render box.
class CodeTextController extends ChangeNotifier {
  /// A controller of [raw], the file's text with its own line endings.
  /// [readOnly] is required, so no host gets an editable view by default.
  /// [executor] null: `platformExecutor` (an isolate on desktop, idle
  /// slices on the web), or `debugDefaultExecutor` when a test set it.
  /// [place] opens the view there; [folds] are kept folds, held until the
  /// first scan lands. `typingPause` is a quiet timer every document
  /// change restarts; when it fires the folds are scanned and the
  /// highlight steps run again (B.7.2).
  new(
    String raw, {
    required bool readOnly,
    CodePlace? place,
    List<KeptFold> folds = const [],
    int tabSize = 4,
    IndentUnit? indent,
    String? language,
    SyntaxFactory? syntax,
    Executor? executor,
    this._typingPause = const Duration(milliseconds: 250),
  }) : _place = ViewPlace(initial: place),
       _model = CodeModel(
         raw,
         options: CodeModelOptions(
           readOnly: readOnly,
           indent: indent,
           tabSize: tabSize,
           language: language,
           syntax: syntax,
           folds: folds,
         ),
         executor: executor ?? platformExecutor(schedule: _idle),
       ) {
    if (place != null) _place.restore(_model, place);
    _highlights = HighlightScheduler(_model, wake: _wake);
    _clean = ValueNotifier(_model.isClean);
    _model
      ..addListener(_onUpdate)
      ..onLanded = _landed;
  }

  /// The web's executor schedule: one slice per idle task (B.13). Flutter's
  /// default scheduling strategy runs no idle task while a transient frame
  /// callback is pending, and `_wake` holds one until the next frame: in a
  /// browser slices wait for that frame, but under a test's fake clock the
  /// event loop re-queues itself forever and `pump` never returns. A test
  /// of this path overrides `binding.schedulingStrategy` (web_test).
  static void _idle(void Function() task) =>
      unawaited(SchedulerBinding.instance.scheduleTask(task, Priority.idle));

  final CodeModel _model;
  final ViewPlace _place;
  final Duration _typingPause;
  late final HighlightScheduler _highlights;
  late final ValueNotifier<bool> _clean;
  final ValueNotifier<CodeUpdate?> _updates = ValueNotifier(null);
  final ValueNotifier<bool> _composing = ValueNotifier(false);
  late final ValueNotifier<FoldRanges> _ranges = ValueNotifier(
    _model.foldRanges,
  );
  RenderCodeText? _box;
  CodeInputClient? _input;
  Timer? _pause;
  bool _stepPending = false;
  bool _disposed = false;

  void _attach(RenderCodeText box) {
    assert(
      _box == null || identical(_box, box),
      'A CodeTextController is attached to one CodeText at a time',
    );
    _box = box;
    _place.attach(box);
  }

  void _detach(RenderCodeText box) {
    if (!identical(_box, box)) return;
    _box = null;
    _place.detach();
  }

  // Text

  /// The document: an O(1) snapshot. A save writes it (`rawChunks`, each
  /// line with its own ending, W1) and passes it to [markSaved] (D4).
  CodeDocument get document => _model.doc;

  /// The text's version; moves only on text changes.
  int get version => _model.version;

  /// Every transaction and every fold-only update, in order.
  ValueListenable<CodeUpdate?> get updates => _updates;

  /// The fold ranges; fires when a scan or a host source's result lands.
  // S2 refreshes it on each update and highlight step; S3 wires the
  // scan's landing itself (C.7.3).
  ValueListenable<FoldRanges> get foldRangesListenable => _ranges;

  /// The changes since [version]; null when it is older than the change
  /// log keeps (256 versions).
  ChangeSet? changesSince(int version) => _model.changesSince(version);

  // Mode

  /// Whether document changes are refused. Live: text, history,
  /// selection, folds and scroll are kept when it flips (R7, a file that
  /// turns read-only keeps its unsaved text), and the input connection
  /// closes or opens with it.
  bool get readOnly => _model.readOnly;

  set readOnly(bool value) {
    if (value == _model.readOnly) return;
    _model.readOnly = value;
    notifyListeners();
  }

  // Selection and composing

  /// The selection.
  CodeSelection get selection => _model.selection;

  /// Sets the selection; folds holding its ends open.
  set selection(CodeSelection value) =>
      _model.dispatch(_model.state.update(selection: value));

  /// The selected text with the file's own line endings, hidden fold text
  /// included.
  String get selectedText => selectedTextOf(_model);

  /// The composing range in document offsets; null when not composing.
  CodeRange? get composing => _model.state.composing;

  /// Whether an input method is composing.
  bool get isComposing => _model.isComposing;

  /// Notifies when a composition starts and when it ends.
  ValueListenable<bool> get composingListenable => _composing;

  /// Commits an open composition as one typing step and ends it in the
  /// engine (one `setEditingState` with composing (-1, -1)); nothing when
  /// not composing. A host calls it before any change from outside (C8,
  /// C-D19): `applyExternal` and `replaceAll` throw while composing.
  void commitComposing() {
    if (!isComposing) return;
    _model.dispatch(
      _model.state.update(clearComposing: true, event: EditEvent.compose),
    );
    _input?.endComposing();
  }

  // Save contract (C.1.2, probe-save-contract §2). A host keeps its save
  // session (base, conflicts, bars, triggers) and calls only these: the
  // document as written, the clean flag, the saved snapshot, and the two
  // ways a change from disk lands. Nothing here reads a file or the
  // clock, and no call joins the whole text (D2, K6, K12).

  /// Whether the content equals the saved snapshot (D1): true again after
  /// typing then deleting the same text, or undoing back to it. O(1) when
  /// the length differs from the saved one, else a compare of the leaves
  /// that differ (K6, K28).
  bool get isClean => _model.isClean;

  /// [isClean], notifying only when it flips (D6: the tab's dot).
  ValueListenable<bool> get clean => _clean;

  /// The text on disk is now [written] (D4): the snapshot a save sent
  /// (`document` taken before the write), so typing during the save leaves
  /// the controller unclean. Breaks the typing undo group (A.7.1).
  void markSaved(CodeDocument written) {
    _model.markSaved(written);
    _syncFlags();
  }

  /// One external transaction from disk (C5, a dirty merge): [edits] in
  /// the current document's lines, each raw line with its terminator, so
  /// endings land exactly (A.5). Caret, selection, folds and find marks
  /// map through it; it is not undoable, and older steps survive unless
  /// it touches them ([history], A.7.3, C9). Throws `StateError` while
  /// composing (CM3): a host commits or holds first (C8).
  void applyExternal(
    List<LineEdit> edits, {
    ExternalHistory history = ExternalHistory.keepMapped,
  }) => _model.applyExternal(edits, history: history);

  /// A clean change from disk, in either mode (C4, C7; the one path,
  /// C-D17): equal leading and trailing lines are kept, the middle becomes
  /// one splice, a line whose only change is its terminator becomes an
  /// ending-only change; no line diff, no line cap, O(lines) compares.
  /// The top line, a caret inside the replaced lines (its line and
  /// column) and folds are kept. `ExternalHistory.clear` (Use theirs)
  /// empties undo and redo. Throws `StateError` while composing.
  void replaceAll(
    String raw, {
    ExternalHistory history = ExternalHistory.keepMapped,
  }) => _model.replaceAll(raw, history: history);

  // Editing

  /// Whether there is a step to undo.
  bool get canUndo => _model.canUndo;

  /// Undoes one step.
  void undo() => _model.undo();

  /// Redoes one step.
  void redo() => _model.redo();

  /// Copies [selectedText] to the clipboard, its breaks as the file has
  /// them.
  Future<void> copy() => copySelection(_model);

  /// Copies the selection and deletes it synchronously (one `cut`
  /// transaction), then awaits the clipboard write.
  Future<void> cut() => cutSelection(_model);

  /// Awaits the clipboard, then inserts at the selection current at
  /// completion as one `paste` transaction, unless read-only, composing or
  /// disposed by then.
  Future<void> paste() => pasteClipboard(_model);

  /// Selects the whole document.
  void selectAll() => _model.run(commands.selectAll);

  // Settings that change no text and no history

  /// Tab stops in cells: 2, 4 or 8.
  int get tabSize => _model.tabSize;

  set tabSize(int value) {
    if (value == _model.tabSize) return;
    _model.tabSize = value;
    notifyListeners();
  }

  /// The indent unit commands use.
  IndentUnit get indent => _model.indent;

  set indent(IndentUnit value) {
    if (value == _model.indent) return;
    _model.indent = value;
    notifyListeners();
  }

  /// The language id: fold profile, comment token and highlighting.
  String? get language => _model.language;

  set language(String? value) {
    if (value == _model.language) return;
    _model.language = value;
    notifyListeners();
  }

  /// Builds the highlight engine in the worker; null: plain text.
  SyntaxFactory? get syntax => _model.syntax;

  set syntax(SyntaxFactory? value) {
    if (identical(value, _model.syntax)) return;
    _model.syntax = value;
    notifyListeners();
  }

  /// Fold sources besides the built-in scanner.
  List<FoldSource> get foldSources => _model.foldSources;

  set foldSources(List<FoldSource> value) {
    _model.foldSources = value;
    notifyListeners();
  }

  // Folds (view state, not history)

  /// What is folded.
  FoldState get folds => _model.folds;

  /// What can fold.
  FoldRanges get foldRanges => _model.foldRanges;

  /// Folds the innermost unfolded range holding [line]; again, the next
  /// one out.
  bool fold(int line) => _model.fold(line);

  /// Unfolds the fold at header [line], else the innermost hiding it;
  /// nothing when no fold sits there (B.8.3). The header's row keeps its
  /// screen y (B.8.4).
  bool unfold(int line) {
    final header = _model.unfoldTarget(line);
    if (header == null || !_model.unfold(line)) return false;
    _place.holdRow(header);
    return true;
  }

  /// A chevron or chip press on [header]: the header's row keeps its
  /// screen y and the content below moves (B.8.4), wherever the caret is.
  bool toggleFold(int header) {
    if (!_model.toggleFold(header)) return false;
    _place.holdRow(header);
    return true;
  }

  /// Whether [fold] at [line] would fold something: a range holding it
  /// is not folded yet. For a command's enabled state. O(log Rf + log F)
  /// a range it steps out of.
  bool canFold(int line) => _model.foldTarget(line) != null;

  /// Whether [unfold] at [line] would open something. O(log F).
  bool canUnfold(int line) => _model.unfoldTarget(line) != null;

  /// Whether [foldAll] has something left to fold: fewer blocks folded
  /// than there are ranges. O(1).
  bool get canFoldAll => _model.folds.count < _model.foldRanges.length;

  /// Folds every range, nested ones too.
  void foldAll() => _model.foldAll();

  /// Opens every fold.
  void unfoldAll() => _model.unfoldAll();

  /// The folds as kept across a relaunch.
  List<KeptFold> get keptFolds => _model.keptFolds;

  /// Restores [kept]: at once when a scan of the current version has
  /// landed, else held until the first scan; by hash within 200 lines.
  void restoreFolds(List<KeptFold> kept) => _model.restoreFolds(kept);

  // Place and reveal

  /// The top line and the caret's line and column; the last known one
  /// while detached.
  CodePlace get place => _place.place(_model);

  /// Opens the view at [place] in the next layout.
  void restore(CodePlace place) => _place.restore(_model, place);

  /// Reveals [range] (B.5.3): folds holding it open, with [select] it is
  /// selected and marked current, and unless it is in view clear of
  /// [clearOf] its first row lands [at] down the viewport in the next
  /// frame. While detached the anchor waits for the next attach and the
  /// answer is `Revealed.shown`.
  Revealed reveal(
    CodeRange range, {
    double at = 0.3,
    Rect? clearOf,
    bool select = false,
  }) => _place.reveal(_model, range, at: at, clearOf: clearOf, select: select);

  /// Puts the caret at [line], [column] (folds holding it open) and
  /// reveals it at 0.3 of the viewport when it is out of view.
  void goTo(int line, {int column = 0}) =>
      _place.goTo(_model, line, column: column);

  /// The rows of [first] to [last] in view, in global coordinates; null
  /// when none is in view or no widget is attached.
  Rect? globalRectOfLines(int first, int last) =>
      _place.globalRectOfLines(first, last);

  /// The selection's part in view, as one rect in global coordinates;
  /// null with nothing selected, none of it in view or no widget
  /// attached. A host floats its own actions over a selection by it.
  Rect? globalRectOfSelection() {
    final box = _box;
    if (box == null || !box.attached || !box.hasSize) return null;
    final local = box.selectionBounds();
    if (local == null) return null;
    return Rect.fromPoints(
      box.localToGlobal(local.topLeft),
      box.localToGlobal(local.bottomRight),
    );
  }

  /// Tests: true when no highlight window or whole pass is pending or in
  /// flight for the current version (B.7.2).
  @visibleForTesting
  bool get debugSpansSettled => _highlights.settled;

  void _onUpdate(CodeUpdate update) {
    if (update.docChanged) {
      _pause?.cancel();
      _pause = Timer(_typingPause, _model.scanFolds);
    }
    _updates.value = update;
    _syncFlags();
    notifyListeners();
  }

  /// A scan's or the cells' result landed: the fold ranges may be new, and
  /// the view lays out and draws again (guides, rows).
  void _landed() {
    if (_disposed) return;
    _ranges.value = _model.foldRanges;
    _box?.workLanded();
  }

  void _syncFlags() {
    _clean.value = _model.isClean;
    _composing.value = _model.isComposing;
    _ranges.value = _model.foldRanges;
  }

  /// The scheduler has work: one step in the next frame.
  void _wake() {
    if (_stepPending || _disposed) return;
    _stepPending = true;
    SchedulerBinding.instance
      ..scheduleFrameCallback((_) => _step())
      ..ensureVisualUpdate();
  }

  void _step() {
    _stepPending = false;
    if (_disposed) return;
    final changed = _highlights.step();
    _ranges.value = _model.foldRanges;
    if (changed.isNotEmpty) _box?.spansChanged(changed);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _pause?.cancel();
    _model
      ..removeListener(_onUpdate)
      ..onLanded = null;
    _highlights.dispose();
    _model.dispose();
    _updates.dispose();
    _clean.dispose();
    _composing.dispose();
    _ranges.dispose();
    super.dispose();
  }
}

// Part B's reach into a controller (B.12.2): top-level functions, not
// members, so they stay out of the public API; `sumi.dart` exports only
// `CodeTextController` from this file.

/// Whether a view of [controller] reads only: always on the web (B.12.1,
/// B.13), else the controller's flag. The scope, the keys, the semantics
/// and the paint all ask this.
bool readOnlyIn(CodeTextController controller) => kIsWeb || controller.readOnly;

/// [controller]'s model.
CodeModel modelOf(CodeTextController controller) => controller._model;

/// [controller]'s place in the view.
ViewPlace viewPlaceOf(CodeTextController controller) => controller._place;

/// [controller]'s highlight scheduler.
HighlightScheduler highlightsOf(CodeTextController controller) =>
    controller._highlights;

/// [box] takes [controller]; a second box while one holds it asserts.
void attachBox(CodeTextController controller, RenderCodeText box) =>
    controller._attach(box);

/// [client] is the input client of [controller]'s view (null: none):
/// [CodeTextController.commitComposing] ends a composition through it.
void attachInput(CodeTextController controller, CodeInputClient? client) =>
    controller._input = client;

/// [box] lets go of [controller].
void detachBox(CodeTextController controller, RenderCodeText box) =>
    controller._detach(box);
