import 'dart:collection';

import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/change/rebase.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/stats.dart';

/// What an external change does to history (A.7.3).
enum ExternalHistory {
  /// Undo entries are rebased over the change; history is cut at the first
  /// entry it touches; redo is cleared.
  keepMapped,

  /// Both stacks are emptied (Use theirs).
  clear,
}

/// Undo and redo stacks of inverted change sets (A.7).
///
/// Grouping (A.7.1, no clock): a recorded transaction joins the open group
/// when its event is in the typing family (`type`, `newline`,
/// `deleteBack`, `deleteForward`, or a `compose` commit), the open group is
/// a typing group, its change touches the caret the group's last
/// transaction left, and nothing broke the group since (a save, an
/// external transaction, any other event, an undo or a redo, [breakGroup],
/// or a transaction with no document change and a changed selection).
/// Every other recorded event is a group of its own. Compose updates are
/// not recorded; on commit the composed net change joins the open typing
/// group; a cancelled composition records nothing.
///
/// Cap (A.7.2): an entry costs 2 × (units its inverse inserts + units its
/// inverse deletes) + 64 bytes; past [capBytes] or [maxGroups], the oldest
/// groups go first; a single group larger than the cap is kept alone. Kept
/// bytes are mirrored in CoreStats.historyBytes.
///
/// A document change that is not recorded and is neither external nor part
/// of a composition (`addToHistory` false) maps the stacks as an external
/// change kept mapped does, so later undos still apply.
final class History {
  /// Stacks capped at [capBytes] and [maxGroups].
  new({this.capBytes = 32 << 20, this.maxGroups = 100000});

  /// The most bytes kept.
  final int capBytes;

  /// The most groups kept.
  final int maxGroups;

  ListQueue<_Group> _undo = ListQueue();
  final List<_Group> _redo = [];
  int _bytes = 0;

  /// Whether the newest undo group takes more typing.
  bool _open = false;

  /// The caret the open group's last transaction left.
  int _caret = 0;

  /// The changes of a composition so far, and the state it started from.
  ChangeSet? _composed;
  CodeState? _composeStart;

  /// Whether there is a group to undo.
  bool get canUndo => _undo.isNotEmpty;

  /// Whether there is a group to redo.
  bool get canRedo => _redo.isNotEmpty;

  /// Bytes kept, per the rule in A.7.2.
  int get bytes => _bytes;

  /// Called by `CodeModel.dispatch` with every transaction. A document
  /// change with `addToHistory` true is recorded per A.7.1; no document
  /// change but a changed selection breaks the open typing group; a change
  /// to neither is ignored. A recorded change clears the redo stack.
  void record(Transaction tr) {
    if (tr.event == EditEvent.compose) return _recordCompose(tr);
    if (tr.docChanged) _endComposition();
    switch (tr.event) {
      case EditEvent.undo || EditEvent.redo || EditEvent.external:
        _open = false;
      case _ when !tr.docChanged:
        if (tr.selection != tr.before.selection) _open = false;
      case _ when !tr.addToHistory:
        _open = false;
        _mapOver(tr.changes);
      case _:
        _push(tr.before, tr.changes, tr.selection, tr.event);
    }
  }

  /// The transaction that undoes the last group from [state] (event
  /// `undo`, selection as before that group, or as the redo of it found
  /// it, revealed as every command's caret is), or null; null while
  /// [state] is composing.
  Transaction? undo(CodeState state) {
    if (state.isComposing || _undo.isEmpty) return null;
    final g = _undo.last;
    if (g.inverse.lengthBefore != state.doc.length) return null;
    _undo.removeLast();
    g
      ..forward = g.inverse.invert(state.doc)
      // Redo puts back the selection undo found, so undo then redo is the
      // identity (HI1).
      ..after = state.selection;
    _redo.add(g);
    _open = false;
    return state.update(
      changes: g.inverse,
      selection: _clamped(g.before, g.inverse.lengthAfter),
      event: EditEvent.undo,
      addToHistory: false,
      scrollIntoView: true,
    );
  }

  /// The transaction that redoes the last undone group from [state] (event
  /// `redo`, selection as the undo found it), or null; null while [state]
  /// is composing.
  Transaction? redo(CodeState state) {
    if (state.isComposing || _redo.isEmpty) return null;
    final g = _redo.last;
    final forward = g.forward!;
    if (forward.lengthBefore != state.doc.length) return null;
    _redo.removeLast();
    // Undo after it puts back the selection redo found.
    g.before = state.selection;
    _undo.addLast(g);
    _open = false;
    return state.update(
      changes: forward,
      selection: _clamped(g.after, forward.lengthAfter),
      event: EditEvent.redo,
      addToHistory: false,
      scrollIntoView: true,
    );
  }

  /// Ends the open typing group.
  void breakGroup() => _open = false;

  /// Maps the stacks over an external change, per A.7.3; each `mapOver`
  /// counted in CoreStats.historyRebases.
  void external(ChangeSet changes, ExternalHistory mode) {
    _open = false;
    _endComposition();
    switch (mode) {
      case ExternalHistory.clear:
        _undo.clear();
        _redo.clear();
        _setBytes(0);
      case ExternalHistory.keepMapped:
        _mapOver(changes);
    }
  }

  /// Rebases the undo stack over [changes] (on the newest document) from
  /// newest to oldest, carrying the change back below each entry; the
  /// first entry it touches is dropped with every older one. Redo is
  /// cleared. Ending-only changes move nothing and touch nothing, so only
  /// the text changes are carried.
  void _mapOver(ChangeSet changes) {
    _redo.clear();
    var e = ChangeSet.trusted(
      changes.textChanges,
      const [],
      changes.lengthBefore,
      changes.lengthAfter,
    );
    if (e.isEmpty || _undo.isEmpty) return _setBytes(_sum(_undo));
    final kept = <_Group>[];
    for (final g in _undo.toList().reversed) {
      // CoreStats is for tests only; counting is its one use here.
      // ignore: invalid_use_of_visible_for_testing_member
      CoreStats.historyRebases++;
      final pair = rebasePair(g.inverse, e);
      if (pair == null) break;
      g
        ..after = g.after.map(e, external: false)
        ..inverse = pair.$1;
      e = pair.$2;
      g.before = g.before.map(e, external: false);
      kept.add(g);
    }
    _undo = ListQueue.of(kept.reversed);
    _setBytes(_sum(_undo));
  }

  void _recordCompose(Transaction tr) {
    if (tr.docChanged) {
      _composeStart ??= tr.before;
      final so = _composed;
      _composed = so == null ? tr.changes : so.compose(tr.changes);
    }
    if (tr.after.composing != null) return;
    final net = _composed;
    final start = _composeStart;
    _composed = null;
    _composeStart = null;
    if (net == null || start == null || net.isEmpty) return;
    // A composition cancelled back to the text it started on records
    // nothing and leaves the stacks as they were (A.7.1).
    if (!tr.addToHistory && tr.after.doc.sameText(start.doc)) return;
    if (tr.addToHistory) {
      _push(start, net, tr.selection, EditEvent.compose);
    } else {
      _open = false;
      _mapOver(net);
    }
  }

  /// A composition left without a commit or a cancel is recorded as if
  /// committed, so the stacks still match the document.
  void _endComposition() {
    final net = _composed;
    final start = _composeStart;
    _composed = null;
    _composeStart = null;
    if (net == null || start == null || net.isEmpty) return;
    _push(start, net, start.selection, EditEvent.compose);
  }

  void _push(
    CodeState before,
    ChangeSet changes,
    CodeSelection after,
    EditEvent event,
  ) {
    for (final g in _redo) {
      _bytes -= g.bytes;
    }
    _redo.clear();
    final inverse = changes.invert(before.doc);
    final typing = _typing.contains(event);
    final top = _undo.isEmpty ? null : _undo.last;
    if (typing &&
        _open &&
        top != null &&
        top.typing &&
        _joins(changes, event, _caret)) {
      _bytes -= top.bytes;
      top
        ..inverse = inverse.compose(top.inverse)
        ..after = after
        ..bytes = _bytesOf(top.inverse);
      _bytes += top.bytes;
    } else {
      final g = _Group(inverse, before.selection, after, typing: typing);
      _undo.addLast(g);
      _bytes += g.bytes;
    }
    _open = typing;
    _caret = after.primary.head;
    while (_undo.length > 1 &&
        (_bytes > capBytes || _undo.length > maxGroups)) {
      _bytes -= _undo.removeFirst().bytes;
    }
    _setBytes(_bytes);
  }

  void _setBytes(int value) {
    // CoreStats is for tests only; counting is its one use here.
    // ignore: invalid_use_of_visible_for_testing_member
    CoreStats.historyBytes += value - _mirrored;
    _mirrored = value;
    _bytes = value;
  }

  /// What this history last added to CoreStats.historyBytes.
  int _mirrored = 0;
}

const Set<EditEvent> _typing = {
  EditEvent.type,
  EditEvent.newline,
  EditEvent.deleteBack,
  EditEvent.deleteForward,
  EditEvent.compose,
};

/// Whether [changes] touches [caret] as A.7.1's item 3 has it: typing at
/// it, a Backspace ending at it, a Delete or a composition starting at it.
bool _joins(ChangeSet changes, EditEvent event, int caret) {
  if (changes.textChanges.length != 1 || changes.endingChanges.isNotEmpty) {
    return false;
  }
  final c = changes.textChanges.single;
  return switch (event) {
    EditEvent.deleteBack => c.to == caret,
    EditEvent.deleteForward || EditEvent.compose => c.from == caret,
    _ => c.from <= caret && caret <= c.to,
  };
}

/// A.7.2's size of an entry whose stored inverse is [inverse].
int _bytesOf(ChangeSet inverse) {
  var units = 0;
  for (final c in inverse.textChanges) {
    units += c.insert.length + (c.to - c.from);
  }
  return 2 * units + 64;
}

int _sum(Iterable<_Group> groups) => groups.fold(0, (sum, g) => sum + g.bytes);

/// [selection] with its ends inside a document of [length].
CodeSelection _clamped(CodeSelection selection, int length) {
  final r = selection.primary;
  if (r.anchor <= length && r.head <= length) return selection;
  return CodeSelection.single(
    SelectionRange(
      r.anchor < length ? r.anchor : length,
      r.head < length ? r.head : length,
    ),
  );
}

/// One undo step: the change that takes the document back to before the
/// group, the selections before and after it, and once undone the change
/// that redoes it.
final class _Group {
  new(this.inverse, this.before, this.after, {required this.typing})
    : bytes = _bytesOf(inverse);

  ChangeSet inverse;
  CodeSelection before;
  CodeSelection after;
  ChangeSet? forward;
  int bytes;
  final bool typing;
}
