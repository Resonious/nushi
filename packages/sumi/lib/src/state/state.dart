import 'package:meta/meta.dart';
import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/pos.dart';

/// What made a transaction; grouping (A.7.1) and fold rules (A.8.5) read
/// it.
enum EditEvent {
  /// Typed text, IME commits, a Tab inserting one tab or unit.
  type,

  /// Return.
  newline,

  /// Backspace by grapheme.
  deleteBack,

  /// Delete by grapheme.
  deleteForward,

  /// ⌥⌫, ⌥⌦, ⌃W-style word deletes.
  deleteWord,

  /// Line delete back and forward, ⌃K.
  deleteLine,

  /// Line move up and down.
  moveLines,

  /// An IME update while composing (not recorded until commit).
  compose,

  /// A paste.
  paste,

  /// A cut.
  cut,

  /// A drop.
  drop,

  /// Indent lines.
  indent,

  /// Outdent lines.
  outdent,

  /// Toggle line comment.
  comment,

  /// An undo.
  undo,

  /// A redo.
  redo,

  /// A disk change, merge or reload (`CodeModel.applyExternal`).
  external,

  /// Selection only.
  select,

  /// Anything else the host does.
  api,
}

/// An editor state: an immutable document, a selection, a composing range
/// and a version.
@immutable
final class CodeState {
  /// A first state: [doc], [selection] (a caret at 0 when null), not
  /// composing, version 0.
  factory({required CodeDocument doc, CodeSelection? selection}) =>
      CodeState.of(
        doc: doc,
        selection: selection ?? CodeSelection.caret(0),
        version: 0,
      );

  /// Every field given: what `Transaction.after` builds. Internal.
  @internal
  const new of({
    required this.doc,
    required this.selection,
    required this.version,
    this.composing,
  });

  /// The document.
  final CodeDocument doc;

  /// The selection.
  final CodeSelection selection;

  /// The IME's marked text, null when not composing; mapped through every
  /// change.
  final CodeRange? composing;

  /// Moves by 1 on every transaction that changes the document, never
  /// otherwise.
  final int version;

  /// Whether marked text is showing.
  bool get isComposing => composing != null && !composing!.isEmpty;

  /// A transaction from this state. [changes] null: no document change.
  /// [selection] null: the old one mapped (A.3.3), with the
  /// line-and-column rule for an `external` [event]: an end inside the old
  /// lines a splice replaces keeps its line index and column, clamped to
  /// the splice's new lines and that line's length; a selection whose ends
  /// both land this way keeps both, else collapses to its head.
  /// [composing] null keeps the old composing range mapped, unless
  /// [clearComposing].
  Transaction update({
    ChangeSet? changes,
    CodeSelection? selection,
    CodeRange? composing,
    bool clearComposing = false,
    EditEvent event = EditEvent.api,
    bool addToHistory = true,
    bool scrollIntoView = false,
  }) => throw UnimplementedError();
}

/// A change from one state to the next.
@immutable
final class Transaction {
  /// Every field given; built by [CodeState.update]. Internal.
  @internal
  const new of({
    required this.before,
    required this.changes,
    required this.selection,
    required this.composing,
    required this.event,
    required this.addToHistory,
    required this.scrollIntoView,
    required this.after,
  });

  /// The state it applies to.
  final CodeState before;

  /// Its changes; empty for a selection-only transaction.
  final ChangeSet changes;

  /// The selection after; when not given to `update`, the old one mapped
  /// (A.3.3).
  final CodeSelection selection;

  /// The composing range after.
  final CodeRange? composing;

  /// What made it.
  final EditEvent event;

  /// Whether history records it.
  final bool addToHistory;

  /// Whether the view reveals the caret after it.
  final bool scrollIntoView;

  /// Whether the document changes.
  bool get docChanged => !changes.isEmpty;

  /// The state after: the changed document, version + 1 when [docChanged]
  /// (the same document and version otherwise, CH5), [selection],
  /// [composing]. Built once by [CodeState.update], which needs the changed
  /// document to map the selection.
  final CodeState after;
}
