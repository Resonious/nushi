// Freeze stubs (stage S1): the lane building this file uses every
// parameter and removes this line.
// ignore_for_file: avoid_unused_constructor_parameters

import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'package:sumi/src/change/splices.dart';

/// Where a fold range came from. The order is the tie-break: a later kind
/// wins.
enum FoldKind {
  /// An indentation block (offSide profiles, Markdown lists).
  indent,

  /// A block comment, a multi-line string or docstring, a fence.
  block,

  /// A Markdown heading's section.
  heading,

  /// A bracket pair.
  bracket,

  /// A host `FoldSource`'s range.
  host,
}

/// A foldable block: lines `header + 1 .. lastHidden` hide behind the
/// header; `lastHidden >= header + 1`.
@immutable
final class FoldRange {
  /// The range of [kind] from [header] to [lastHidden].
  const new(this.header, this.lastHidden, this.kind);

  /// The line that stays shown.
  final int header;

  /// The last hidden line.
  final int lastHidden;

  /// Where it came from.
  final FoldKind kind;

  /// Lines hidden when folded.
  int get hiddenCount => lastHidden - header;

  @override
  bool operator ==(Object other) =>
      other is FoldRange &&
      other.header == header &&
      other.lastHidden == lastHidden &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(header, lastHidden, kind);

  @override
  String toString() => 'FoldRange($header→$lastHidden ${kind.name})';
}

/// Every foldable range of one document version, sorted by header, nested
/// or disjoint, at most one per header. Stored in sorted blocks of at most
/// 64 ranges with a Fenwick tree over the blocks' line deltas, so a splice
/// shifts what follows it without touching every range.
@immutable
final class FoldRanges {
  /// Takes ownership of the arrays (the worker never reuses an array it
  /// posted). Headers ascending.
  factory fromArrays(
    int version,
    Int32List headers,
    Int32List lastHidden,
    Uint8List kinds,
  ) => throw UnimplementedError();

  /// No range, version -1: before any scan.
  static final FoldRanges none = FoldRanges.fromArrays(
    -1,
    Int32List(0),
    Int32List(0),
    Uint8List(0),
  );

  /// The document version they were scanned on (or mapped to).
  int get version => throw UnimplementedError();

  /// Rf, the number of ranges.
  int get length => throw UnimplementedError();

  /// The [i]th range by header.
  FoldRange operator [](int i) => throw UnimplementedError();

  /// The range whose header is [line], or null. O(log Rf).
  FoldRange? startingAt(int line) => throw UnimplementedError();

  /// The innermost range that holds [line] (header or hidden).
  /// O(log Rf + depth).
  FoldRange? innermostHolding(int line) => throw UnimplementedError();

  /// Shifted through [splices]; ranges a splice touches are dropped until
  /// the next scan. O(log Rf + blocks a splice touches)
  /// (CoreStats.foldBlocksMapped).
  FoldRanges map(LineSplices splices, int newVersion) =>
      throw UnimplementedError();

  /// This merged with a host source's ranges, already in this version's
  /// lines (the model maps a late host result first, A.13); host wins on an
  /// equal header; crossing ranges dropped by the nesting pass (A.8.3.4).
  FoldRanges merge(List<FoldRange> host) => throw UnimplementedError();
}
