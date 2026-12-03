// CoreStats is for tests only; counting is its one use here.
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:typed_data';

import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/tree.dart' show evenSpans;

/// The most spans a leaf holds.
const int spanLeafMax = 64;

/// The fewest spans a leaf other than a lone root holds.
const int spanLeafMin = 16;

/// The most children a branch holds.
const int spanBranchMax = 32;

/// The fewest children a branch other than a lone root holds.
const int spanBranchMin = 8;

/// Below every line: the start of a running maximum or a floor. Written
/// without a shift, since on the web a shifted negative number turns
/// unsigned (`-1 << 30` is 3,221,225,472 there).
const int beforeLines = -0x40000000;

/// One span: a header line, a last line and what goes with it.
typedef Span<P> = ({int header, int last, P data});

/// A node and the line its values count from: a span's line is its stored
/// value plus `base`.
typedef Placed<P> = ({SpanNode<P> node, int base});

/// Nodes built since the program started; a caller takes the difference
/// to count the nodes one update built (`CoreStats.foldBlocksMapped`).
int spanNodesBuilt = 0;

/// A node of a persistent span tree (A.8.1, A.8.4): leaves of sorted spans,
/// branches whose children each carry a line shift, so moving every span
/// after a line rewrites one path and the shifts beside it. Nodes are never
/// changed once built; an update copies the path it changes and shares the
/// rest. Every entry a node is built with counts in
/// CoreStats.foldEntriesTouched.
sealed class SpanNode<P> {
  /// Spans under the node.
  int get count;

  /// The first span's header, in the node's lines.
  int get first;

  /// The last span's header, in the node's lines.
  int get lastHeader;

  /// The largest last line under the node, in the node's lines.
  int get maxLast;

  /// Whether the node holds fewer entries than its kind's minimum.
  bool get small;
}

/// Up to [spanLeafMax] spans, sorted by header.
final class SpanLeaf<P> extends SpanNode<P> {
  /// A leaf owning [headers], [lasts] and [data] (one each a span).
  new(this.headers, this.lasts, this.data) : maxLast = _max(lasts) {
    spanNodesBuilt++;
    CoreStats.foldEntriesTouched += headers.length;
  }

  /// Each span's header.
  final Int32List headers;

  /// Each span's last line.
  final Int32List lasts;

  /// Each span's data.
  final List<P> data;

  @override
  final int maxLast;

  @override
  int get count => headers.length;

  @override
  int get first => headers[0];

  @override
  int get lastHeader => headers[headers.length - 1];

  @override
  bool get small => headers.length < spanLeafMin;

  /// The number of spans whose header is at most [line].
  int countAtOrBefore(int line) {
    var lo = 0;
    var hi = headers.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (headers[mid] <= line) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  static int _max(Int32List values) {
    var m = beforeLines;
    for (final v in values) {
      if (v > m) m = v;
    }
    return m;
  }
}

/// Up to [spanBranchMax] children of one height, each with its shift.
final class SpanBranch<P> extends SpanNode<P> {
  /// A branch over [children], child `c`'s lines moved by `shifts[c]`.
  factory(List<SpanNode<P>> children, Int32List shifts) {
    final starts = Int32List(children.length + 1);
    var maxLast = beforeLines;
    for (var c = 0; c < children.length; c++) {
      starts[c + 1] = starts[c] + children[c].count;
      final last = children[c].maxLast + shifts[c];
      if (last > maxLast) maxLast = last;
    }
    spanNodesBuilt++;
    CoreStats.foldEntriesTouched += children.length;
    return SpanBranch._(children, shifts, starts, maxLast);
  }

  new _(this.children, this.shifts, this.starts, this.maxLast);

  /// The children, in order.
  final List<SpanNode<P>> children;

  /// Each child's shift.
  final Int32List shifts;

  /// The index of each child's first span, then the count.
  final Int32List starts;

  @override
  final int maxLast;

  @override
  int get count => starts[children.length];

  @override
  int get first => children[0].first + shifts[0];

  @override
  int get lastHeader => children.last.lastHeader + shifts[children.length - 1];

  @override
  bool get small => children.length < spanBranchMin;

  /// The child holding span [i] (0 <= i < count).
  int childAt(int i) {
    var lo = 0;
    var hi = children.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (starts[mid] <= i) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo - 1;
  }

  /// The last child whose first header is at most [line], or -1.
  int lastChildAtOrBefore(int line) {
    var lo = 0;
    var hi = children.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (children[mid].first + shifts[mid] <= line) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo - 1;
  }
}

/// Leaves over ascending [spans], about [spanLeafMax] each.
List<Placed<P>> leavesOf<P>(List<Span<P>> spans) => [
  if (spans.isNotEmpty)
    for (final (a, b) in evenSpans(spans.length, spanLeafMax))
      (
        node: SpanLeaf(
          Int32List.fromList([for (var i = a; i < b; i++) spans[i].header]),
          Int32List.fromList([for (var i = a; i < b; i++) spans[i].last]),
          [for (var i = a; i < b; i++) spans[i].data],
        ),
        base: 0,
      ),
];

/// [nodes] (one height, in order) under even branches of at most
/// [spanBranchMax] children.
List<Placed<P>> grouped<P>(List<Placed<P>> nodes) => [
  if (nodes.isNotEmpty)
    for (final (a, b) in evenSpans(nodes.length, spanBranchMax))
      (
        node: SpanBranch([
          for (var i = a; i < b; i++) nodes[i].node,
        ], Int32List.fromList([for (var i = a; i < b; i++) nodes[i].base])),
        base: 0,
      ),
];

/// One root over [level] (one height, in order), or null when empty; a
/// root branch of one child gives way to that child.
Placed<P>? rootOf<P>(List<Placed<P>> level) {
  if (level.isEmpty) return null;
  var nodes = level;
  while (nodes.length > 1) {
    nodes = grouped(nodes);
  }
  var top = nodes.single;
  for (
    var node = top.node;
    node is SpanBranch<P> && node.children.length == 1;
    node = top.node
  ) {
    top = (node: node.children.single, base: top.base + node.shifts[0]);
  }
  return top;
}

/// [nodes] (one height, in order) with every node under its minimum
/// joined to a neighbour.
List<Placed<P>> settled<P>(List<Placed<P>> nodes) {
  final out = List.of(nodes);
  var i = 0;
  while (i < out.length) {
    if (out.length == 1 || !out[i].node.small) {
      i++;
      continue;
    }
    final lo = i + 1 < out.length ? i : i - 1;
    final both = joined(out[lo], out[lo + 1]);
    out.replaceRange(lo, lo + 2, both);
    i = lo;
    if (both.length == 2) i++;
  }
  return out;
}

/// Siblings [a] and [b] as one node, or two even ones when one would hold
/// too many.
List<Placed<P>> joined<P>(Placed<P> a, Placed<P> b) {
  final d = b.base - a.base;
  switch ((a.node, b.node)) {
    case (final SpanLeaf<P> x, final SpanLeaf<P> y):
      final n = x.count + y.count;
      final headers = Int32List(n)..setAll(0, x.headers);
      final lasts = Int32List(n)..setAll(0, x.lasts);
      for (var k = 0; k < y.count; k++) {
        headers[x.count + k] = y.headers[k] + d;
        lasts[x.count + k] = y.lasts[k] + d;
      }
      final data = [...x.data, ...y.data];
      return [
        for (final (s, e) in evenSpans(n, spanLeafMax))
          (
            node: SpanLeaf(
              Int32List.sublistView(headers, s, e),
              Int32List.sublistView(lasts, s, e),
              data.sublist(s, e),
            ),
            base: a.base,
          ),
      ];
    case (final SpanBranch<P> x, final SpanBranch<P> y):
      final children = [...x.children, ...y.children];
      final shifts = Int32List(children.length)..setAll(0, x.shifts);
      for (var c = 0; c < y.children.length; c++) {
        shifts[x.children.length + c] = y.shifts[c] + d;
      }
      return [
        for (final (s, e) in evenSpans(children.length, spanBranchMax))
          (
            node: SpanBranch(
              children.sublist(s, e),
              Int32List.sublistView(shifts, s, e),
            ),
            base: a.base,
          ),
      ];
    default:
      throw StateError('siblings of different heights');
  }
}

/// Removals and shifts in old lines: a span whose header is in [removed]
/// leaves, and one whose header passes `k` of [ends] moves by
/// `deltas[k - 1]`.
final class SpanCut {
  /// [removed], [ends] and [deltas] ascending, [deltas] running sums.
  new(this.removed, this.ends, this.deltas);

  /// Headers to drop, ascending.
  final List<int> removed;

  /// Lines from which a shift applies, ascending.
  final List<int> ends;

  /// The shift from each end on.
  final List<int> deltas;

  /// How many of [ends] are at most [line].
  int passed(int line) => _countAtMost(ends, line);

  /// The shift of a header that passed [k] ends.
  int shiftOf(int k) => k == 0 ? 0 : deltas[k - 1];

  /// Whether a header in [lo]..[hi] is removed.
  bool removesIn(int lo, int hi) {
    final i = _countAtMost(removed, lo - 1);
    return i < removed.length && removed[i] <= hi;
  }

  static int _countAtMost(List<int> sorted, int line) {
    var lo = 0;
    var hi = sorted.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (sorted[mid] <= line) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}

/// [node] at [base] through [cut]: a node no removal or shift boundary
/// meets is shared with its new shift; the others are rebuilt, the
/// result settled.
List<Placed<P>> cutNode<P>(SpanNode<P> node, int base, SpanCut cut) {
  final lo = node.first + base;
  final hi = node.lastHeader + base;
  final k = cut.passed(lo);
  if (k == cut.passed(hi) && !cut.removesIn(lo, hi)) {
    return [(node: node, base: base + cut.shiftOf(k))];
  }
  switch (node) {
    case SpanLeaf<P>():
      final headers = <int>[];
      final lasts = <int>[];
      final data = <P>[];
      for (var i = 0; i < node.count; i++) {
        final at = node.headers[i] + base;
        if (cut.removesIn(at, at)) continue;
        final shift = cut.shiftOf(cut.passed(at));
        headers.add(node.headers[i] + shift);
        lasts.add(node.lasts[i] + shift);
        data.add(node.data[i]);
      }
      if (headers.isEmpty) return const [];
      return [
        (
          node: SpanLeaf(
            Int32List.fromList(headers),
            Int32List.fromList(lasts),
            data,
          ),
          base: base,
        ),
      ];
    case SpanBranch<P>():
      return grouped(
        settled([
          for (var c = 0; c < node.children.length; c++)
            ...cutNode(node.children[c], base + node.shifts[c], cut),
        ]),
      );
  }
}

/// [node] at [base] with [span] added, replacing a span with its header:
/// one path copied, a node split when it overflows.
List<Placed<P>> insertNode<P>(SpanNode<P> node, int base, Span<P> span) {
  switch (node) {
    case SpanLeaf<P>():
      final at = span.header - base;
      final i = node.countAtOrBefore(at);
      final same = i > 0 && node.headers[i - 1] == at;
      final from = same ? i - 1 : i;
      final headers = [...node.headers.take(from), at, ...node.headers.skip(i)];
      final lasts = [
        ...node.lasts.take(from),
        span.last - base,
        ...node.lasts.skip(i),
      ];
      final data = [...node.data.take(from), span.data, ...node.data.skip(i)];
      return [
        for (final (s, e) in evenSpans(headers.length, spanLeafMax))
          (
            node: SpanLeaf(
              Int32List.fromList(headers.sublist(s, e)),
              Int32List.fromList(lasts.sublist(s, e)),
              data.sublist(s, e),
            ),
            base: base,
          ),
      ];
    case SpanBranch<P>():
      final c = node.lastChildAtOrBefore(span.header - base);
      final into = c < 0 ? 0 : c;
      return grouped([
        for (var i = 0; i < node.children.length; i++)
          if (i == into)
            ...insertNode(node.children[i], base + node.shifts[i], span)
          else
            (node: node.children[i], base: base + node.shifts[i]),
      ]);
  }
}
