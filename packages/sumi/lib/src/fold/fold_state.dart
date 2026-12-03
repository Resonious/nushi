import 'package:meta/meta.dart';
import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/fold/fold_range.dart';
import 'package:sumi/src/fold/kept_fold.dart';
import 'package:sumi/src/fold/reanchor.dart';
import 'package:sumi/src/fold/span_blocks.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/unicode/fnv.dart';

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
  new _(this._spans, List<KeptFold> pending, {this.shiftedFrom})
    : pending = List.unmodifiable(pending);

  /// [spans] (ascending) with the crossing ones dropped.
  factory _with(List<Span<FoldMark>> spans, List<KeptFold> pending) =>
      FoldState._(SpanBlocks.fromSorted(nestedOnly(spans)), pending);

  /// Nothing folded.
  static final FoldState empty = FoldState._(
    SpanBlocks<FoldMark>.fromSorted(const []),
    const [],
  );

  final SpanBlocks<FoldMark> _spans;

  /// Folds waiting for the next scan to re-anchor: kept folds restored
  /// before any scan (A.13), and folds whose header line an external
  /// splice replaced (A.8.5).
  final List<KeptFold> pending;

  /// The state [map] made this one from when it only moved that one's
  /// folds with the lines (an own edit that opened none): the lines they
  /// hide are the old ones carried through the splices, so the row index
  /// needs no fold update. Null otherwise.
  @internal
  final FoldState? shiftedFrom;

  /// The outermost folded blocks, built once on first use (each span read
  /// counts in CoreStats.foldBlocksBuilt).
  late final List<FoldedBlock> _outer = _outermostOf(_spans);

  /// Whether nothing is folded or pending.
  bool get isEmpty => _spans.length == 0 && pending.isEmpty;

  /// Folded blocks by header, ascending (nested ones included).
  Iterable<FoldedBlock> get blocks => _spans.spans.map(_block);

  /// The outermost folded spans (header, lastHidden), ascending: what hides
  /// rows.
  Iterable<({int header, int lastHidden})> get outermost =>
      _outer.map((b) => (header: b.header, lastHidden: b.lastHidden));

  /// Whether [line] is hidden by a fold.
  bool isHidden(int line) => hiding(line) != null;

  /// The outermost folded block hiding [line], or null. Read from the
  /// blocks, so a new state answers without building [outermost].
  FoldedBlock? hiding(int line) {
    final found = _spans.holding(line, hidden: true);
    if (found.isEmpty) return null;
    final i = found.last;
    return _block((
      header: _spans.header(i),
      last: _spans.last(i),
      data: _spans.data(i),
    ));
  }

  /// The folded block whose header is [header], or null.
  FoldedBlock? at(int header) {
    final i = _spans.indexOfHeader(header);
    return i < 0
        ? null
        : _block((header: header, last: _spans.last(i), data: _spans.data(i)));
  }

  /// [range] folded, its hashes read from [doc].
  FoldState fold(FoldRange range, CodeDocument doc) {
    if (range.lastHidden < range.header + 1) return this;
    final hashes = foldHashes(doc.lineReader(), range.header, range.lastHidden);
    final span = (
      header: range.header,
      last: range.lastHidden,
      data: (
        kind: range.kind,
        headHash: hashes.headHash,
        bodyHash: hashes.bodyHash,
      ),
    );
    return FoldState._with(_merged(_spans.spans, [span]), pending);
  }

  /// The fold at [header] opened.
  FoldState unfold(int header) {
    final i = _spans.indexOfHeader(header);
    return i < 0 ? this : _without({i});
  }

  /// Opens every fold hiding [line].
  FoldState unfoldHolding(int line) {
    final found = _spans.holding(line, hidden: true);
    return found.isEmpty ? this : _without(found.toSet());
  }

  /// Opens every fold hiding any end of [selection] (decision 6: a caret
  /// move, a jump or a find hit that lands inside a fold opens it).
  FoldState revealing(CodeSelection selection, CodeDocument doc) {
    if (_spans.length == 0) return this;
    var state = this;
    for (final r in selection.ranges) {
      for (final offset in [r.anchor, r.head]) {
        final line = doc.lineAt(offset);
        if (state.isHidden(line)) state = state.unfoldHolding(line);
      }
    }
    return state;
  }

  /// Folds every range in [ranges] (nested ones too). O(Rf)
  /// (CoreStats.foldBlocksBuilt).
  FoldState foldAll(FoldRanges ranges, CodeDocument doc) {
    final reader = doc.lineReader();
    final spans = <Span<FoldMark>>[];
    for (var i = 0; i < ranges.length; i++) {
      final r = ranges[i];
      final hashes = foldHashes(reader, r.header, r.lastHidden);
      spans.add((
        header: r.header,
        last: r.lastHidden,
        data: (
          kind: r.kind,
          headHash: hashes.headHash,
          bodyHash: hashes.bodyHash,
        ),
      ));
      // CoreStats is for tests only; counting is its one use here.
      // ignore: invalid_use_of_visible_for_testing_member
      CoreStats.foldBlocksBuilt++;
    }
    return FoldState._(SpanBlocks.fromSorted(spans), pending);
  }

  /// Opens every fold, pending ones included.
  FoldState unfoldAll() => empty;

  /// Through a transaction's changes, per A.8.5.
  FoldState map(
    ChangeSet changes,
    CodeDocument before,
    CodeDocument after, {
    required bool external,
  }) {
    if (changes.textChanges.isEmpty || isEmpty) return this;
    final splices = changes.splices(before);
    final moved = [
      for (final k in pending) _loose(k, splices, after.lineCount),
    ];
    var shifted = !external;
    final spans = _spans.map(
      splices,
      reach: 0,
      decide: (h, l, mark) {
        if (external && _replacesLine(changes.textChanges, before, h)) {
          moved.add(
            _loose(
              KeptFold(h, l, mark.headHash, mark.bodyHash),
              splices,
              after.lineCount,
            ),
          );
          return null;
        }
        final hidden = before.lineEnd(l);
        if (!external &&
            _meets(changes.textChanges, before.lineStart(h + 1), hidden)) {
          shifted = false;
          return null;
        }
        final header = after.lineAt(
          changes.mapPos(before.lineStart(h), assoc: Assoc.after),
        );
        final last = after.lineAt(changes.mapPos(hidden));
        if (last < header + 1) {
          shifted = false;
          return null;
        }
        // New lines inside the hidden range are shown by the row index
        // until a fold update hides them.
        if (shifted && _newLinesMeet(splices, header + 1, last)) {
          shifted = false;
        }
        if (external || splices.mapLine(h) >= 0) {
          return (header: header, last: last, data: mark);
        }
        final headHash = fnv1a32(after.lineText(header).trim());
        return (
          header: header,
          last: last,
          data: (kind: mark.kind, headHash: headHash, bodyHash: mark.bodyHash),
        );
      },
    );
    return FoldState._(spans, moved, shiftedFrom: shifted ? this : null);
  }

  /// Against a new scan of [doc]: a block whose header starts no range
  /// opens; one whose range's end moved takes the new end; every pending
  /// fold is re-anchored (A.8.6) and leaves [pending].
  ///
  /// [unseen] is for a scan of an older version mapped to [doc]: a block
  /// whose header line it says the scan never saw (an edit since replaced
  /// it) is kept as it is, for a scan of the current version to decide.
  FoldState check(
    FoldRanges ranges,
    CodeDocument doc, {
    bool Function(int header)? unseen,
  }) {
    if (identical(ranges, FoldRanges.none)) return this;
    final kept = <Span<FoldMark>>[];
    for (final s in _spans.spans) {
      final r = ranges.startingAt(s.header);
      if (r == null) {
        if (unseen != null && unseen(s.header)) kept.add(s);
        continue;
      }
      kept.add((
        header: s.header,
        last: r.lastHidden,
        data: (
          kind: r.kind,
          headHash: s.data.headHash,
          bodyHash: s.data.bodyHash,
        ),
      ));
    }
    return FoldState._with(
      _merged(kept, reanchor(pending, doc, ranges)),
      const [],
    );
  }

  /// For the app's kept file: outermost blocks first, then nested, each by
  /// line, then [pending], so a save before the next scan keeps those.
  List<KeptFold> get kept {
    final outer = {for (final b in _outer) b.header};
    KeptFold keep(Span<FoldMark> s) =>
        KeptFold(s.header, s.last, s.data.headHash, s.data.bodyHash);
    return [
      for (final s in _spans.spans)
        if (outer.contains(s.header)) keep(s),
      for (final s in _spans.spans)
        if (!outer.contains(s.header)) keep(s),
      ...pending,
    ];
  }

  /// Re-anchors [kept] on [doc] (A.8.6) against [ranges]: one map from
  /// headHash to lines over the 200-line windows around the old headers,
  /// each line hashed once (CoreStats.linesHashed); each fold takes the
  /// matching line nearest its old header within 200 lines, bodyHash
  /// breaking ties, which must start a range in [ranges]; unmatched ones
  /// are dropped. With `FoldRanges.none` (no scan yet) [kept] becomes
  /// [pending], replacing what was there (A.13: a later restore replaces a
  /// pending list), and the first [check] applies it.
  FoldState restore(List<KeptFold> kept, CodeDocument doc, FoldRanges ranges) {
    if (identical(ranges, FoldRanges.none)) return FoldState._(_spans, kept);
    return FoldState._with(
      _merged(_spans.spans, reanchor(kept, doc, ranges)),
      pending,
    );
  }

  FoldState _without(Set<int> indices) {
    var i = 0;
    final left = [
      for (final s in _spans.spans)
        if (!indices.contains(i++)) s,
    ];
    return FoldState._(SpanBlocks.fromSorted(left), pending);
  }

  /// [base] and [added] by header, an added span replacing a base one on
  /// the same header.
  static List<Span<FoldMark>> _merged(
    Iterable<Span<FoldMark>> base,
    List<Span<FoldMark>> added,
  ) {
    final byHeader = {
      for (final s in base) s.header: s,
      for (final s in added) s.header: s,
    };
    return byHeader.values.toList()
      ..sort((a, b) => a.header.compareTo(b.header));
  }

  static FoldedBlock _block(Span<FoldMark> s) => FoldedBlock(
    s.header,
    s.last,
    s.data.kind,
    s.data.headHash,
    s.data.bodyHash,
  );

  static List<FoldedBlock> _outermostOf(SpanBlocks<FoldMark> spans) {
    final out = <FoldedBlock>[];
    var end = -1;
    for (final s in spans.spans) {
      // CoreStats is for tests only; counting is its one use here.
      // ignore: invalid_use_of_visible_for_testing_member
      CoreStats.foldBlocksBuilt++;
      if (s.header <= end) continue;
      out.add(_block(s));
      end = s.last;
    }
    return out;
  }

  /// [k] moved through [splices]: a line a splice replaced keeps its place
  /// in the splice's new lines, clamped to them and to [lineCount].
  static KeptFold _loose(KeptFold k, LineSplices splices, int lineCount) {
    var header = splices.mapLine(k.header);
    if (header < 0) {
      var delta = 0;
      for (final s in splices.list) {
        if (k.header < s.fromLine + s.oldCount) {
          final offset = k.header - s.fromLine;
          final inside = offset < s.newCount ? offset : s.newCount - 1;
          header = s.fromLine + delta + (inside < 0 ? 0 : inside);
          break;
        }
        delta += s.newCount - s.oldCount;
      }
    }
    if (header >= lineCount) header = lineCount - 1;
    if (header < 0) header = 0;
    return KeptFold(
      header,
      header + k.lastHidden - k.header,
      k.headHash,
      k.bodyHash,
    );
  }

  /// Whether [changes] (sorted) remove or replace units of line [line] of
  /// [doc], its break included: a pure insertion at its start only pushes
  /// it down (A.8.5).
  static bool _replacesLine(List<Change> changes, CodeDocument doc, int line) =>
      _meets(changes, doc.lineStart(line) + 1, doc.lineEnd(line));

  /// Whether a splice's new lines meet lines [first]..[last] of the
  /// document after [splices].
  static bool _newLinesMeet(LineSplices splices, int first, int last) {
    var delta = 0;
    for (final s in splices.list) {
      final start = s.fromLine + delta;
      if (start > last) return false;
      if (s.newCount > 0 && start + s.newCount - 1 >= first) return true;
      delta += s.newCount - s.oldCount;
    }
    return false;
  }

  /// Whether any of [changes] (sorted) meets offsets [from]..[to].
  static bool _meets(List<Change> changes, int from, int to) {
    var lo = 0;
    var hi = changes.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (changes[mid].to < from) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo < changes.length && changes[lo].from <= to;
  }
}
