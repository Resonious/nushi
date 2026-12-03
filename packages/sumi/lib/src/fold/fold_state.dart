import 'package:meta/meta.dart';
import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/fold/fold_range.dart';
import 'package:sumi/src/fold/kept_fold.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/text/document.dart';

/// A folded block as kept in the state: its range and the hashes that find
/// it again (A.8.6).
@immutable
final class FoldedBlock {
  /// The block.
  const new(
    this.header,
    this.lastHidden,
    this.kind,
    this.headHash,
    this.bodyHash,
  );

  /// The header line.
  final int header;

  /// The last hidden line.
  final int lastHidden;

  /// The range's kind.
  final FoldKind kind;

  /// FNV-1a 32 of the trimmed header line's UTF-16 units.
  final int headHash;

  /// FNV-1a 32 of the first non-blank hidden line, trimmed; 0 when none.
  final int bodyHash;

  @override
  bool operator ==(Object other) =>
      other is FoldedBlock &&
      other.header == header &&
      other.lastHidden == lastHidden &&
      other.kind == kind &&
      other.headHash == headHash &&
      other.bodyHash == bodyHash;

  @override
  int get hashCode => Object.hash(header, lastHidden, kind, headHash, bodyHash);

  @override
  String toString() => 'FoldedBlock($header→$lastHidden)';
}

/// What is folded: view state, never in the document or the undo history.
/// Blocks are kept as FoldRanges keeps ranges (sorted blocks of at most 64
/// with a Fenwick tree over line deltas), so `map` costs O(log F + blocks
/// a splice touches), counted in CoreStats.foldBlocksMapped.
///
/// Through edits (A.8.5): a header maps by its line start with
/// `Assoc.after`, `lastHidden` by its line end with `Assoc.before`; an own
/// edit intersecting the hidden lines opens the fold; an external one
/// keeps it folded with its mapped extent until the next [check]; a fold
/// whose header line an external splice replaced goes to [pending] with
/// its old hashes.
@immutable
final class FoldState {
  /// Nothing folded.
  static final FoldState empty = throw UnimplementedError();

  /// Whether nothing is folded or pending.
  bool get isEmpty => throw UnimplementedError();

  /// Folded blocks by header, ascending (nested ones included).
  Iterable<FoldedBlock> get blocks => throw UnimplementedError();

  /// The outermost folded spans (header, lastHidden), ascending: what hides
  /// rows.
  Iterable<({int header, int lastHidden})> get outermost =>
      throw UnimplementedError();

  /// Folds waiting for the next scan to re-anchor: kept folds restored
  /// before any scan (A.13), and folds whose header line an external
  /// splice replaced (A.8.5).
  List<KeptFold> get pending => throw UnimplementedError();

  /// Whether [line] is hidden by a fold. O(log F).
  bool isHidden(int line) => throw UnimplementedError();

  /// The outermost folded block hiding [line], or null.
  FoldedBlock? hiding(int line) => throw UnimplementedError();

  /// The folded block whose header is [header], or null.
  FoldedBlock? at(int header) => throw UnimplementedError();

  /// [range] folded, its hashes read from [doc].
  FoldState fold(FoldRange range, CodeDocument doc) =>
      throw UnimplementedError();

  /// The fold at [header] opened.
  FoldState unfold(int header) => throw UnimplementedError();

  /// Opens every fold hiding [line].
  FoldState unfoldHolding(int line) => throw UnimplementedError();

  /// Opens every fold hiding any end of [selection] (decision 6: a caret
  /// move, a jump or a find hit that lands inside a fold opens it).
  FoldState revealing(CodeSelection selection, CodeDocument doc) =>
      throw UnimplementedError();

  /// Folds every range in [ranges] (nested ones too). O(Rf)
  /// (CoreStats.foldBlocksBuilt).
  FoldState foldAll(FoldRanges ranges, CodeDocument doc) =>
      throw UnimplementedError();

  /// Opens every fold.
  FoldState unfoldAll() => throw UnimplementedError();

  /// Through a transaction's changes, per A.8.5.
  FoldState map(
    ChangeSet changes,
    CodeDocument before,
    CodeDocument after, {
    required bool external,
  }) => throw UnimplementedError();

  /// Against a new scan of [doc]: a block whose header starts no range
  /// opens; one whose range's end moved takes the new end; every pending
  /// fold is re-anchored (A.8.6) and leaves [pending].
  FoldState check(FoldRanges ranges, CodeDocument doc) =>
      throw UnimplementedError();

  /// For the app's kept file: outermost blocks first, then nested, each by
  /// line.
  List<KeptFold> get kept => throw UnimplementedError();

  /// Re-anchors [kept] on [doc] (A.8.6) against [ranges]: one map from
  /// headHash to lines over the 200-line windows around the old headers,
  /// each line hashed once (CoreStats.linesHashed); each fold takes the
  /// matching line nearest its old header within 200 lines, bodyHash
  /// breaking ties, which must start a range in [ranges]; unmatched ones
  /// are dropped. With `FoldRanges.none` (no scan yet) every entry goes to
  /// [pending] and the first [check] applies them.
  FoldState restore(List<KeptFold> kept, CodeDocument doc, FoldRanges ranges) =>
      throw UnimplementedError();
}
