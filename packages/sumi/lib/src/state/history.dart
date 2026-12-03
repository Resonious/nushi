import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/state/state.dart';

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
final class History {
  /// Stacks capped at [capBytes] and [maxGroups].
  new({this.capBytes = 32 << 20, this.maxGroups = 100000});

  /// The most bytes kept.
  final int capBytes;

  /// The most groups kept.
  final int maxGroups;

  /// Whether there is a group to undo.
  bool get canUndo => throw UnimplementedError();

  /// Whether there is a group to redo.
  bool get canRedo => throw UnimplementedError();

  /// Bytes kept, per the rule in A.7.2.
  int get bytes => throw UnimplementedError();

  /// Called by `CodeModel.dispatch` with every transaction. A document
  /// change with `addToHistory` true is recorded per A.7.1; no document
  /// change but a changed selection breaks the open typing group; a change
  /// to neither is ignored. A recorded change clears the redo stack.
  void record(Transaction tr) => throw UnimplementedError();

  /// The transaction that undoes the last group from [state] (event
  /// `undo`, selection as before that group), or null; null while
  /// [state] is composing.
  Transaction? undo(CodeState state) => throw UnimplementedError();

  /// The transaction that redoes the last undone group from [state] (event
  /// `redo`), or null; null while [state] is composing.
  Transaction? redo(CodeState state) => throw UnimplementedError();

  /// Ends the open typing group.
  void breakGroup() => throw UnimplementedError();

  /// Maps the stacks over an external change, per A.7.3; each `mapOver`
  /// counted in CoreStats.historyRebases.
  void external(ChangeSet changes, ExternalHistory mode) =>
      throw UnimplementedError();
}
