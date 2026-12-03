// CoreStats is for tests only; counting is its one use here.
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:math' as math;

import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/fold/span_tree.dart';
import 'package:sumi/src/stats.dart';

export 'package:sumi/src/fold/span_tree.dart' show Span;

/// Decides a span a splice touches, given in old lines: its new span, or
/// null to drop it.
typedef SpanDecide<P> = Span<P>? Function(int header, int last, P data);

/// A span and its index.
typedef Held<P> = ({int index, Span<P> span});

/// Spans sorted by header, nested or disjoint, at most one per header, in
/// a persistent tree of sorted leaves of at most 64 spans whose branches
/// carry line shifts (span_tree.dart), so a splice shifts what follows it
/// by rewriting one path (A.8.1, A.8.4). Immutable: every update shares
/// the nodes it does not change, so it costs O(log n) nodes plus the
/// spans it touches, never one entry per block.
final class SpanBlocks<P> {
  new _(this._root);

  /// Spans from ascending [spans], which must be nested or disjoint.
  factory fromSorted(List<Span<P>> spans) =>
      SpanBlocks._(rootOf(leavesOf(spans)));

  final Placed<P>? _root;

  /// The number of spans.
  int get length => _root?.node.count ?? 0;

  /// Span [i]. O(log n).
  Span<P> at(int i) {
    RangeError.checkValueInInterval(i, 0, length - 1, 'index');
    var (:node, :base) = _root!;
    var k = i;
    while (node is SpanBranch<P>) {
      CoreStats.foldEntriesTouched++;
      final c = node.childAt(k);
      k -= node.starts[c];
      base += node.shifts[c];
      node = node.children[c];
    }
    final leaf = node as SpanLeaf<P>;
    return (
      header: leaf.headers[k] + base,
      last: leaf.lasts[k] + base,
      data: leaf.data[k],
    );
  }

  /// Every span, ascending.
  Iterable<Span<P>> get spans => spansFrom(0);

  /// The spans from index [i] on, ascending.
  Iterable<Span<P>> spansFrom(int i) sync* {
    final root = _root;
    if (root == null || i >= length) return;
    yield* _from(root.node, root.base, math.max(0, i));
  }

  static Iterable<Span<P>> _from<P>(
    SpanNode<P> node,
    int base,
    int skip,
  ) sync* {
    switch (node) {
      case SpanLeaf<P>():
        for (var k = skip; k < node.count; k++) {
          CoreStats.foldEntriesTouched++;
          yield (
            header: node.headers[k] + base,
            last: node.lasts[k] + base,
            data: node.data[k],
          );
        }
      case SpanBranch<P>():
        for (var c = node.childAt(skip); c < node.children.length; c++) {
          yield* _from(
            node.children[c],
            base + node.shifts[c],
            math.max(0, skip - node.starts[c]),
          );
        }
    }
  }

  /// The index of the span whose header is [line], or -1. O(log n).
  int indexOfHeader(int line) {
    final found = _atOrBefore(line);
    return found != null && found.span.header == line ? found.index : -1;
  }

  /// The index of the last span whose header is at most [line], or -1.
  /// O(log n).
  int lastAtOrBefore(int line) => _atOrBefore(line)?.index ?? -1;

  Held<P>? _atOrBefore(int line) {
    final root = _root;
    if (root == null) return null;
    var (:node, :base) = root;
    if (node.first + base > line) return null;
    var index = 0;
    while (node is SpanBranch<P>) {
      CoreStats.foldEntriesTouched++;
      final c = node.lastChildAtOrBefore(line - base);
      index += node.starts[c];
      base += node.shifts[c];
      node = node.children[c];
    }
    final leaf = node as SpanLeaf<P>;
    final k = leaf.countAtOrBefore(line - base) - 1;
    return (
      index: index + k,
      span: (
        header: leaf.headers[k] + base,
        last: leaf.lasts[k] + base,
        data: leaf.data[k],
      ),
    );
  }

  /// The spans holding [line] (`header <= line <= last`, or
  /// `header < line` when [hidden]), innermost first; with [all] false
  /// only the innermost. Subtrees whose spans all end above [line] are
  /// skipped whole, so the cost is a path per span found.
  List<Held<P>> holding(int line, {required bool hidden, bool all = true}) {
    final out = <Held<P>>[];
    final root = _root;
    if (root != null) {
      _holding(
        root.node,
        root.base,
        0,
        hidden ? line - 1 : line,
        line,
        all,
        out,
      );
    }
    return out;
  }

  /// Adds the spans under [node] with a header at most [x] and a last line
  /// at least [line] to [out], last first; true once [all] is false and
  /// one is found.
  static bool _holding<P>(
    SpanNode<P> node,
    int base,
    int index,
    int x,
    int line,
    bool all,
    List<Held<P>> out,
  ) {
    CoreStats.foldEntriesTouched++;
    if (node.first + base > x || node.maxLast + base < line) return false;
    switch (node) {
      case SpanLeaf<P>():
        for (var k = node.countAtOrBefore(x - base) - 1; k >= 0; k--) {
          CoreStats.foldEntriesTouched++;
          if (node.lasts[k] + base < line) continue;
          out.add((
            index: index + k,
            span: (
              header: node.headers[k] + base,
              last: node.lasts[k] + base,
              data: node.data[k],
            ),
          ));
          if (!all) return true;
        }
      case SpanBranch<P>():
        for (var c = node.lastChildAtOrBefore(x - base); c >= 0; c--) {
          final child = node.children[c];
          final at = base + node.shifts[c];
          if (_holding(child, at, index + node.starts[c], x, line, all, out)) {
            return true;
          }
        }
    }
    return false;
  }

  /// This with [span] added, replacing a span with the same header.
  /// O(log n): one path copied.
  SpanBlocks<P> withSpan(Span<P> span) {
    final root = _root;
    if (root == null) return SpanBlocks._(rootOf(leavesOf([span])));
    return SpanBlocks._(rootOf(insertNode(root.node, root.base, span)));
  }

  /// This without the spans whose headers are in [headers] (ascending).
  /// O(log n) per header: their paths copied.
  SpanBlocks<P> without(List<int> headers) {
    final root = _root;
    if (headers.isEmpty || root == null) return this;
    final cut = SpanCut(headers, const [], const []);
    return SpanBlocks._(rootOf(cutNode(root.node, root.base, cut)));
  }

  /// Shifted through [splices] (old lines); a span a splice touches (its
  /// lines `header .. last + reach` meet the splice's old lines) goes to
  /// [decide] once, in index order, with its old lines; a decided span
  /// whose header is not past the one decided before it is dropped, and
  /// one landing on an untouched span's header replaces it. Counts each
  /// node built in CoreStats.foldBlocksMapped: the paths to the touched
  /// spans and to each splice's end.
  SpanBlocks<P> map(
    LineSplices splices, {
    required int reach,
    required SpanDecide<P> decide,
  }) {
    final root = _root;
    if (splices.list.isEmpty || root == null) return this;
    final built = spanNodesBuilt;
    final touched = <int, Span<P>>{};
    for (final s in splices.list) {
      final from = s.fromLine - reach;
      final end = s.fromLine + s.oldCount;
      for (final h in holding(from, hidden: false)) {
        touched[h.index] = h.span;
      }
      var i = lastAtOrBefore(from) + 1;
      for (final span in spansFrom(i)) {
        if (span.header >= end) break;
        touched[i++] = span;
      }
    }
    final order = touched.keys.toList()..sort();
    final decided = <int, Span<P>>{};
    for (final i in order) {
      final s = touched[i]!;
      final next = decide(s.header, s.last, s.data);
      if (next != null) decided[i] = next;
    }
    final ends = <int>[];
    final deltas = <int>[];
    var running = 0;
    for (final s in splices.list) {
      ends.add(s.fromLine + s.oldCount);
      deltas.add(running += s.newCount - s.oldCount);
    }
    final cut = SpanCut(
      [for (final i in order) touched[i]!.header],
      ends,
      deltas,
    );
    final SpanBlocks<P> out;
    if (order.length > 64 && order.length * 16 > length) {
      out = _rebuilt(cut, decided);
    } else {
      var next = SpanBlocks<P>._(rootOf(cutNode(root.node, root.base, cut)));
      var placed = beforeLines;
      for (final span in decided.values) {
        if (span.header <= placed) continue;
        placed = span.header;
        next = next.withSpan(span);
      }
      out = next;
    }
    CoreStats.foldBlocksMapped += spanNodesBuilt - built;
    return out;
  }

  /// [map]'s result for a splice touching many spans: every span read
  /// once, in order, and the tree built again.
  SpanBlocks<P> _rebuilt(SpanCut cut, Map<int, Span<P>> decided) {
    final out = <Span<P>>[];
    var i = 0;
    for (final s in spans) {
      final index = i++;
      final Span<P>? next;
      if (cut.removesIn(s.header, s.header)) {
        next = decided[index];
      } else {
        final d = cut.shiftOf(cut.passed(s.header));
        next = (header: s.header + d, last: s.last + d, data: s.data);
      }
      if (next == null) continue;
      if (out.isNotEmpty && next.header <= out.last.header) continue;
      out.add(next);
    }
    return SpanBlocks.fromSorted(out);
  }
}

/// [spans] (ascending by header) without the ones that cross an earlier
/// span (A.8.3.4, VS Code's `sanitizeRanges`).
List<Span<P>> nestedOnly<P>(Iterable<Span<P>> spans) {
  final out = <Span<P>>[];
  final open = <int>[];
  for (final s in spans) {
    while (open.isNotEmpty && open.last < s.header) {
      open.removeLast();
    }
    if (open.isNotEmpty && s.last > open.last) continue;
    if (out.isNotEmpty && out.last.header == s.header) continue;
    open.add(s.last);
    out.add(s);
  }
  return out;
}
