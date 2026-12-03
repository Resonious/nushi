import 'dart:math';

import 'package:meta/meta.dart';
import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/change/splices.dart';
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
  /// composing, version 0. Throws RangeError when [selection] leaves
  /// [doc].
  factory({required CodeDocument doc, CodeSelection? selection}) {
    final sel = selection ?? CodeSelection.caret(0);
    _checkInside(sel, null, doc.length);
    return CodeState.of(doc: doc, selection: sel, version: 0);
  }

  /// Every field given, already checked: what `Transaction.after` builds.
  /// Internal.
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
  }) {
    final set = changes ?? ChangeSet.empty(doc.length);
    if (set.lengthBefore != doc.length) {
      throw ArgumentError.value(set, 'changes', 'not for this document');
    }
    final changed = !set.isEmpty;
    final next = changed ? set.apply(doc) : doc;
    var sel = selection ?? _mapSelection(set, next, event);
    if (selection == null &&
        event != EditEvent.select &&
        sel.primary.goalX != null) {
      final r = sel.primary;
      sel = CodeSelection.single(
        SelectionRange(r.anchor, r.head, bias: r.bias),
      );
    }
    final CodeRange? comp;
    if (clearComposing) {
      comp = null;
    } else if (composing != null) {
      comp = composing;
    } else {
      comp = _mapComposing(set);
    }
    _checkInside(sel, comp, next.length);
    return Transaction.of(
      before: this,
      changes: set,
      selection: sel,
      composing: comp,
      event: event,
      addToHistory: addToHistory,
      scrollIntoView: scrollIntoView,
      after: CodeState.of(
        doc: next,
        selection: sel,
        version: changed ? version + 1 : version,
        composing: comp,
      ),
    );
  }

  /// Throws RangeError unless every end of [selection] and [composing]
  /// lies in a document of [length].
  static void _checkInside(
    CodeSelection selection,
    CodeRange? composing,
    int length,
  ) {
    for (final r in selection.ranges) {
      RangeError.checkValueInInterval(r.anchor, 0, length, 'anchor');
      RangeError.checkValueInInterval(r.head, 0, length, 'head');
    }
    if (composing != null) {
      RangeError.checkValueInInterval(composing.start, 0, length, 'start');
      RangeError.checkValueInInterval(composing.end, 0, length, 'end');
    }
  }

  /// The selection through [set] (A.3.3), its ends snapped to clusters of
  /// [next] when text changed.
  CodeSelection _mapSelection(
    ChangeSet set,
    CodeDocument next,
    EditEvent event,
  ) {
    if (set.textChanges.isEmpty) return selection;
    final external = event == EditEvent.external;
    final r = selection.primary;
    final mapped = external
        ? _byLineAndColumn(set, next, r) ?? selection.map(set, external: true)
        : selection.map(set, external: false);
    return mapped.snapped(next);
  }

  /// A.3.3's line-and-column rule for an external change: an end inside a
  /// replaced range (its start included) keeps its line, relative to its
  /// splice, and its column, clamped. Null when neither end is inside one.
  CodeSelection? _byLineAndColumn(
    ChangeSet set,
    CodeDocument next,
    SelectionRange r,
  ) {
    final splices = set.splices(doc);
    final anchor = r.isEmpty ? null : _kept(set, splices, next, r.anchor);
    final head = _kept(set, splices, next, r.head);
    if (r.isEmpty) return head == null ? null : CodeSelection.caret(head);
    if (anchor == null && head == null) return null;
    if (anchor != null && head != null) {
      return CodeSelection.single(SelectionRange(anchor, head));
    }
    final h =
        head ?? SelectionRange.caret(r.head).map(set, external: true).head;
    return CodeSelection.caret(h);
  }

  /// [offset] by its line and column when a text change of [set] replaces
  /// the text around it; null otherwise.
  int? _kept(
    ChangeSet set,
    LineSplices splices,
    CodeDocument next,
    int offset,
  ) {
    // A replacement's start is inside it (the first replaced line's
    // start), and so is the document's end when it runs to it through a
    // last line that is not empty (that line is among the replaced
    // ones); a pure insertion holds nothing.
    final inside = set.textChanges.any(
      (c) =>
          c.from < c.to &&
          c.from <= offset &&
          (offset < c.to || offset == c.to && _endsLastLine(offset)),
    );
    if (!inside) return null;
    final pos = doc.posAt(offset);
    var delta = 0;
    for (final s in splices.list) {
      if (pos.line < s.fromLine + s.oldCount) {
        final first = s.fromLine + delta;
        final line = first + min<int>(pos.line - s.fromLine, s.newCount - 1);
        return next.lineStart(line) +
            min<int>(pos.column, next.lineLength(line));
      }
      delta += s.newCount - s.oldCount;
    }
    return null;
  }

  /// Whether [offset] is the document's end, after a last line that is
  /// not empty.
  bool _endsLastLine(int offset) =>
      offset == doc.length && doc.lineLength(doc.lineCount - 1) > 0;

  /// The composing range through [set]: start after, end before; null
  /// once the change removed it.
  CodeRange? _mapComposing(ChangeSet set) {
    final c = composing;
    if (c == null || set.textChanges.isEmpty) return c;
    final start = set.mapPos(c.start, assoc: Assoc.after);
    final end = set.mapPos(c.end);
    if (c.isEmpty) return CodeRange.collapsed(set.mapPos(c.start));
    return start < end ? CodeRange(start, end) : null;
  }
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
