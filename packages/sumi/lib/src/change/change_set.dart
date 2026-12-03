// Freeze stubs (stage S1): the lane building this file uses every
// parameter and removes this line.
// ignore_for_file: avoid_unused_constructor_parameters

import 'package:meta/meta.dart';
import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/line_ending.dart';

/// One replacement in old-document offsets: [from]..[to] becomes [insert];
/// or, built with [Change.ending], an ending-only change of one break.
@immutable
final class Change {
  /// Offsets [from]..[to] of the old document become [insert].
  const new(this.from, this.to, this.insert, {this.endings})
    : endingOnly = false,
      ending = null;

  /// The break at [breakOffset] (the offset of a line's end) keeps its
  /// place and takes [ending]: no text changes, so it maps every offset to
  /// itself, touches nothing and makes no splice (A.3.2, A.7.3).
  const new ending(int breakOffset, LineEnding this.ending)
    : endingOnly = true,
      from = breakOffset,
      to = breakOffset,
      insert = '',
      endings = null;

  /// Whether this is an ending-only change.
  final bool endingOnly;

  /// First old offset replaced.
  final int from;

  /// Old offset just past the replaced units.
  final int to;

  /// Logical text; breaks are `\n`.
  final String insert;

  /// The ending of each `\n` in [insert], in order; null: each takes the
  /// document's dominant ending (A.5), the dominant ending of the document
  /// the set applies to.
  final List<LineEnding>? endings;

  /// The ending an ending-only change gives its break; null otherwise.
  final LineEnding? ending;

  @override
  String toString() => endingOnly
      ? 'Change.ending($from, $ending)'
      : 'Change($from, $to, ${insert.length} units)';
}

/// How a position at a change's edge moves: stays before inserted text, or
/// goes after it.
enum Assoc {
  /// Stays before text inserted at it.
  before,

  /// Goes after text inserted at it.
  after,
}

/// A set of changes to one document, sorted and non-overlapping, in the old
/// document's offsets (CodeMirror 6's ChangeSet).
@immutable
final class ChangeSet {
  /// Throws ArgumentError on overlapping or unsorted changes, offsets past
  /// [lengthBefore], or a `LineEnding.none` in any `Change.endings` (only
  /// the document's last line has none, and an insertion never makes it).
  factory(List<Change> changes, int lengthBefore) => throw UnimplementedError();

  /// No change to a document of [length].
  factory empty(int length) => throw UnimplementedError();

  /// Length of the document the changes apply to.
  int get lengthBefore => throw UnimplementedError();

  /// Length of the document they produce.
  int get lengthAfter => throw UnimplementedError();

  /// Whether there is no change at all (ending-only changes count).
  bool get isEmpty => throw UnimplementedError();

  /// The changes, sorted (an unmodifiable list).
  List<Change> get changes => throw UnimplementedError();

  /// The document after the changes. O(changes × log n + inserted);
  /// through `CodeDocument.replace` and `CodeDocument.withEnding`.
  CodeDocument apply(CodeDocument doc) => throw UnimplementedError();

  /// The changes that undo this one on the document it produces; keeps the
  /// endings of the breaks it removes from [before], so undo is byte exact
  /// (CH1).
  ChangeSet invert(CodeDocument before) => throw UnimplementedError();

  /// This, then [next] (which applies to this one's result).
  ChangeSet compose(ChangeSet next) => throw UnimplementedError();

  /// [pos] in the new document; a position inside a deleted range lands at
  /// the change's new start ([Assoc.before]) or new end ([Assoc.after]).
  int mapPos(int pos, {Assoc assoc = Assoc.before}) =>
      throw UnimplementedError();

  /// This change set rebased over [other] (both on the same document); null
  /// when a change of this one intersects or touches a change of [other].
  /// Ending-only changes of either side never touch.
  ChangeSet? mapOver(ChangeSet other) => throw UnimplementedError();

  /// Whether any change intersects or touches one of [other]'s (same
  /// document); ending-only changes never do.
  bool touches(ChangeSet other) => throw UnimplementedError();

  /// Whole-line view of the changes on [before] (A.3.2).
  LineSplices splices(CodeDocument before) => throw UnimplementedError();
}
