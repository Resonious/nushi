import 'package:meta/meta.dart';

import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/pos.dart';

/// Which side of a soft-wrap edge a caret at that offset draws on: the next
/// row's start (downstream) or the previous row's end (upstream).
enum CaretBias {
  /// The next row's start.
  downstream,

  /// The previous row's end.
  upstream,
}

/// One selected range: [anchor] stays, [head] moves; [goalX] is the pixel
/// x a vertical move aims for (set and read by Part B); [bias] says where a
/// head at a wrap edge is drawn (B.6.2). Pure Dart: the core never reads
/// [goalX]. Equality includes [goalX] and [bias].
@immutable
final class SelectionRange {
  /// From [anchor] to [head], either order.
  const new(
    this.anchor,
    this.head, {
    this.goalX,
    this.bias = CaretBias.downstream,
  });

  /// A collapsed range at [offset].
  const new caret(int offset, {this.bias = CaretBias.downstream})
    : anchor = offset,
      head = offset,
      goalX = null;

  /// The end that stays.
  final int anchor;

  /// The end that moves; the caret.
  final int head;

  /// The pixel x a vertical move aims for; null when none.
  final double? goalX;

  /// Where a head at a wrap edge is drawn.
  final CaretBias bias;

  /// The smaller end.
  int get start => anchor < head ? anchor : head;

  /// The larger end.
  int get end => anchor < head ? head : anchor;

  /// Whether the range is a caret.
  bool get isEmpty => anchor == head;

  /// [start] to [end].
  CodeRange get range => CodeRange(start, end);

  /// This range through [changes], by A.3.3's rules: a non-empty range's
  /// start with `Assoc.after` and end with `Assoc.before` (it collapses
  /// when the change removed it); a caret with `Assoc.after` for text
  /// arriving exactly at it when [external], else `Assoc.before`; [goalX]
  /// cleared and [bias] reset to downstream whenever the head moves. The
  /// line-and-column rule for ends inside lines an external splice
  /// replaces needs the documents: `CodeState.update` applies it for an
  /// `external` event and calls this for every other end.
  SelectionRange map(ChangeSet changes, {required bool external}) =>
      throw UnimplementedError();

  @override
  bool operator ==(Object other) =>
      other is SelectionRange &&
      other.anchor == anchor &&
      other.head == head &&
      other.goalX == goalX &&
      other.bias == bias;

  @override
  int get hashCode => Object.hash(anchor, head, goalX, bias);

  @override
  String toString() => 'SelectionRange($anchor, $head)';
}

/// The selection: a list of ranges with a main one. v1 builds and accepts
/// one range (asserted, SE2); the list is there so more carets need no API
/// change. Equality compares [ranges] element by element and [main].
@immutable
final class CodeSelection {
  /// The selection of [ranges] with [main] the primary. v1 asserts one
  /// range (SE2).
  new(List<SelectionRange> ranges, {this.main = 0})
    : assert(ranges.length == 1, 'v1 holds one selection range'),
      _primary = ranges[main];

  /// The selection of one [range].
  const new single(SelectionRange range) : _primary = range, main = 0;

  /// A caret at [offset].
  factory caret(int offset) =>
      CodeSelection.single(SelectionRange.caret(offset));

  final SelectionRange _primary;

  /// The ranges, length 1 in v1 (an unmodifiable list).
  List<SelectionRange> get ranges => List.unmodifiable([_primary]);

  /// The index of the main range; 0 in v1.
  final int main;

  /// The main range.
  SelectionRange get primary => _primary;

  /// Every range through [changes] (A.3.3).
  CodeSelection map(ChangeSet changes, {required bool external}) =>
      throw UnimplementedError();

  /// Every end moved to the nearest grapheme cluster boundary of its line
  /// (start back, end forward; a caret to the nearer boundary, ties back).
  /// A long line is read by its chunks, never joined.
  CodeSelection snapped(CodeDocument doc) => throw UnimplementedError();

  @override
  bool operator ==(Object other) =>
      other is CodeSelection &&
      other.main == main &&
      other._primary == _primary;

  @override
  int get hashCode => Object.hash(_primary, main);

  @override
  String toString() => 'CodeSelection($_primary)';
}
