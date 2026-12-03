import 'package:meta/meta.dart';
import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/fold/fold_lines.dart';
import 'package:sumi/src/fold/fold_range.dart';
import 'package:sumi/src/fold/folded_block.dart';
import 'package:sumi/src/fold/kept_fold.dart';
import 'package:sumi/src/fold/reanchor.dart';
import 'package:sumi/src/fold/span_blocks.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/unicode/fnv.dart';

export 'package:sumi/src/fold/folded_block.dart';

/// How a fold state was made from another: that state's [FoldState.id],
/// and the line ranges (flat as `[first0, last0, …]`, in the new state's
/// lines) outside which every line is hidden exactly when it was hidden
/// before, carried through the edit's splices. The row index rewrites
/// only those ranges (A.9).
typedef FoldChange = ({int from, List<int> regions});

/// What is folded: view state, never in the document or the undo history.
/// Blocks are kept as FoldRanges keeps ranges (a persistent tree of sorted
/// leaves of at most 64 with line shifts on its branches), so `map` costs
/// O(log F + blocks a splice touches), counted in
/// CoreStats.foldBlocksMapped.
///
/// Through edits (A.8.5): a header maps by its line start with
/// `Assoc.after`, `lastHidden` by its line end with `Assoc.before`; an own
/// edit intersecting the hidden lines opens the fold; an external one
/// keeps it folded with its mapped extent until the next [check]; a fold
/// whose header line an external splice replaced goes to [pending] with
/// its old hashes.
@immutable
final class FoldState {
  new _(this._spans, List<KeptFold> pending, {this.change})
    : pending = List.unmodifiable(pending),
      id = _ids++;

  /// [spans] (ascending) with the crossing ones dropped.
  factory _with(
    List<Span<FoldMark>> spans,
    List<KeptFold> pending, {
    required FoldState from,
  }) {
    final next = SpanBlocks.fromSorted(nestedOnly(spans));
    return FoldState._(
      next,
      pending,
      change: (from: from.id, regions: differingLines(from._spans, next)),
    );
  }

  /// Nothing folded.
  static final FoldState empty = FoldState._(
    SpanBlocks<FoldMark>.fromSorted(const []),
    const [],
  );

  static int _ids = 0;

  final SpanBlocks<FoldMark> _spans;

  /// Folds waiting for the next scan to re-anchor: kept folds restored
  /// before any scan (A.13), and folds whose header line an external
  /// splice replaced (A.8.5).
  final List<KeptFold> pending;

  /// This state's own number, which a [FoldChange] names.
  @internal
  final int id;

  /// How this state was made from the one `FoldChange.from` names, or null
  /// when it is not known (Fold all, Unfold all), so the row index reads
  /// every line.
  @internal
  final FoldChange? change;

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

  /// How many blocks are folded, nested ones included. O(1).
  int get count => _spans.length;

  /// The outermost folded block hiding [line], or null. Read from the
  /// blocks, so a new state answers without building [outermost].
  FoldedBlock? hiding(int line) {
    final found = _spans.holding(line, hidden: true);
    return found.isEmpty ? null : _block(found.last.span);
  }

  /// Calls [run] with runs of hidden lines that together are exactly the
  /// hidden lines of [first]..[last], in order. O(log F) a run.
  @internal
  void eachHiddenRun(int first, int last, void Function(int, int) run) {
    var at = first;
    while (at <= last) {
      final held = _spans.holding(at, hidden: true);
      if (held.isNotEmpty) {
        var end = at;
        for (final h in held) {
          if (h.span.last > end) end = h.span.last;
        }
        run(at, end < last ? end : last);
        at = end + 1;
        continue;
      }
      final i = _spans.lastAtOrBefore(at - 1) + 1;
      if (i >= _spans.length) return;
      final header = _spans.at(i).header;
      if (header >= last) return;
      at = header + 1;
    }
  }

  /// The folded blocks whose headers lie in [first]..[last], nested ones
  /// included, ascending. O(log F + blocks found).
  @internal
  Iterable<FoldedBlock> blocksIn(int first, int last) sync* {
    for (var i = _spans.lastAtOrBefore(first - 1) + 1; i < _spans.length; i++) {
      final s = _spans.at(i);
      if (s.header > last) return;
      yield _block(s);
    }
  }

  /// The folded block whose header is [header], or null.
  FoldedBlock? at(int header) {
    final i = _spans.indexOfHeader(header);
    return i < 0 ? null : _block(_spans.at(i));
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
    // As the nesting pass over every span would (A.8.3.4), but local: the
    // fold replaces one on its header, is dropped when it crosses the
    // innermost fold holding its header, and drops the folds it crosses,
    // those starting inside it and ending past it.
    final gone = <Span<FoldMark>>[];
    final same = _spans.indexOfHeader(range.header);
    if (same >= 0) gone.add(_spans.at(same));
    final inner = _spans.holding(range.header, hidden: true, all: false);
    final crossed =
        inner.isNotEmpty && inner.first.span.last < range.lastHidden;
    if (!crossed) {
      for (final h in _spans.holding(range.lastHidden + 1, hidden: true)) {
        if (h.span.header > range.header) gone.add(h.span);
      }
    }
    final regions = [range.header + 1, range.lastHidden];
    final dropped = _drop(gone, regions);
    return crossed
        ? dropped
        : FoldState._(
            dropped._spans.withSpan(span),
            pending,
            change: (from: id, regions: regions),
          );
  }

  /// The fold at [header] opened.
  FoldState unfold(int header) {
    final i = _spans.indexOfHeader(header);
    return i < 0 ? this : _drop([_spans.at(i)], []);
  }

  /// Opens every fold hiding [line].
  FoldState unfoldHolding(int line) {
    final found = _spans.holding(line, hidden: true);
    return found.isEmpty ? this : _drop([for (final h in found) h.span], []);
  }

  /// The innermost folded block hiding [line], or null.
  @internal
  FoldedBlock? innermostHiding(int line) {
    final found = _spans.holding(line, hidden: true, all: false);
    return found.isEmpty ? null : _block(found.first.span);
  }

  /// Opens every fold hiding any end of [selection] (decision 6: a caret
  /// move, a jump or a find hit that lands inside a fold opens it).
  FoldState revealing(CodeSelection selection, CodeDocument doc) {
    if (_spans.length == 0) return this;
    final gone = <int, Span<FoldMark>>{};
    for (final r in selection.ranges) {
      for (final offset in [r.anchor, r.head]) {
        for (final h in _spans.holding(doc.lineAt(offset), hidden: true)) {
          gone[h.span.header] = h.span;
        }
      }
    }
    return gone.isEmpty ? this : _drop(gone.values.toList(), []);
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

  /// Through a transaction's changes, per A.8.5. The change's regions are
  /// the splices' new lines and the lines of every fold that left.
  FoldState map(
    ChangeSet changes,
    CodeDocument before,
    CodeDocument after, {
    required bool external,
  }) {
    if (changes.textChanges.isEmpty || isEmpty) return this;
    final splices = changes.splices(before);
    final moved = [
      for (final k in pending) looseFold(k, splices, after.lineCount),
    ];
    final regions = <int>[];
    var delta = 0;
    for (final s in splices.list) {
      final from = s.fromLine + delta;
      if (s.newCount > 0) regions.addAll([from, from + s.newCount - 1]);
      delta += s.newCount - s.oldCount;
    }
    int headerOf(int h) =>
        after.lineAt(changes.mapPos(before.lineStart(h), assoc: Assoc.after));
    int lastOf(int l) => after.lineAt(changes.mapPos(before.lineEnd(l)));
    // A fold that leaves shows the lines it hid, as mapped.
    void left(int h, int l) => regions.addAll([headerOf(h) + 1, lastOf(l)]);
    final spans = _spans.map(
      splices,
      reach: 0,
      decide: (h, l, mark) {
        if (external && replacesLine(changes.textChanges, before, h)) {
          moved.add(
            looseFold(
              KeptFold(h, l, mark.headHash, mark.bodyHash),
              splices,
              after.lineCount,
            ),
          );
          left(h, l);
          return null;
        }
        final hidden = before.lineEnd(l);
        if (!external &&
            changesMeet(changes.textChanges, before.lineStart(h + 1), hidden)) {
          left(h, l);
          return null;
        }
        final header = headerOf(h);
        final last = lastOf(l);
        if (last < header + 1) {
          left(h, l);
          return null;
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
    return FoldState._(spans, moved, change: (from: id, regions: regions));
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
      mergedSpans(kept, reanchor(pending, doc, ranges)),
      const [],
      from: this,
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
    if (identical(ranges, FoldRanges.none)) {
      return FoldState._(_spans, kept, change: (from: id, regions: const []));
    }
    return FoldState._with(
      mergedSpans(_spans.spans, reanchor(kept, doc, ranges)),
      pending,
      from: this,
    );
  }

  /// This without [spans] (each one of this state's), their hidden lines
  /// added to [regions] once (a span inside another adds nothing): their
  /// paths copied, O(log F) each.
  FoldState _drop(List<Span<FoldMark>> spans, List<int> regions) {
    spans.sort((a, b) => a.header.compareTo(b.header));
    var end = -1;
    for (final s in spans) {
      if (s.last <= end) continue;
      regions.addAll([s.header + 1, s.last]);
      end = s.last;
    }
    final headers = [for (final s in spans) s.header];
    return FoldState._(
      _spans.without(headers),
      pending,
      change: (from: id, regions: regions),
    );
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
}
