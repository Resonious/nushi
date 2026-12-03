import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/fold/span_blocks.dart';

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
  const new _(this.version, this._spans);

  /// Takes ownership of the arrays (the worker never reuses an array it
  /// posted). Headers ascending.
  factory fromArrays(
    int version,
    Int32List headers,
    Int32List lastHidden,
    Uint8List kinds,
  ) => FoldRanges._(
    version,
    SpanBlocks.fromSorted([
      for (var i = 0; i < headers.length; i++)
        (
          header: headers[i],
          last: lastHidden[i],
          data: FoldKind.values[kinds[i]],
        ),
    ]),
  );

  /// No range, version -1: before any scan.
  static final FoldRanges none = FoldRanges.fromArrays(
    -1,
    Int32List(0),
    Int32List(0),
    Uint8List(0),
  );

  /// The document version they were scanned on (or mapped to).
  final int version;

  final SpanBlocks<FoldKind> _spans;

  /// Rf, the number of ranges.
  int get length => _spans.length;

  /// The [i]th range by header.
  FoldRange operator [](int i) {
    final s = _spans.at(i);
    return FoldRange(s.header, s.last, s.data);
  }

  /// The range whose header is [line], or null. O(log Rf).
  FoldRange? startingAt(int line) {
    final i = _spans.indexOfHeader(line);
    return i < 0 ? null : this[i];
  }

  /// The innermost range that holds [line] (header or hidden).
  /// O(log Rf + depth).
  FoldRange? innermostHolding(int line) {
    final found = _spans.holding(line, hidden: false, all: false);
    if (found.isEmpty) return null;
    final s = found.first.span;
    return FoldRange(s.header, s.last, s.data);
  }

  /// Shifted through [splices]; ranges a splice touches are dropped until
  /// the next scan. O(log Rf + blocks a splice touches)
  /// (CoreStats.foldBlocksMapped). A range is touched when a splice meets
  /// its lines from the header to the line after the last hidden one (a
  /// closer's line, or the next block's start).
  FoldRanges map(LineSplices splices, int newVersion) => FoldRanges._(
    newVersion,
    _spans.map(splices, reach: 1, decide: (_, _, _) => null),
  );

  /// This merged with a host source's ranges, already in this version's
  /// lines (the model maps a late host result first, A.13); host wins on an
  /// equal header; crossing ranges dropped by the nesting pass (A.8.3.4).
  FoldRanges merge(List<FoldRange> host) {
    if (host.isEmpty) return this;
    final byHeader = <int, Span<FoldKind>>{
      for (final s in _spans.spans) s.header: s,
      for (final r in host)
        if (r.lastHidden >= r.header + 1)
          r.header: (header: r.header, last: r.lastHidden, data: r.kind),
    };
    final sorted = byHeader.values.toList()
      ..sort((a, b) => a.header.compareTo(b.header));
    return FoldRanges._(version, SpanBlocks.fromSorted(nestedOnly(sorted)));
  }
}
