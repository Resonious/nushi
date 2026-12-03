import 'package:sumi/src/display/cell_run.dart';

/// A long line's chunk runs composed in a segment tree (A.9, RW12): the
/// run of every chunk before a given one in O(log chunks), so a chunk's
/// start cells never scan the line. Internal to `LongLineRows`.
final class RunTree {
  /// The tree of [runs], in order, at [tabSize].
  factory(List<CellRun> runs, int tabSize) {
    final n = runs.length;
    var leaves = 1;
    while (leaves < n) {
      leaves *= 2;
    }
    final tree = List<CellRun>.filled(2 * leaves, _none)
      ..setRange(leaves, leaves + n, runs);
    for (var i = leaves - 1; i > 0; i--) {
      tree[i] = tree[2 * i].then(tree[2 * i + 1], tabSize);
    }
    return RunTree._(tree, leaves, tabSize);
  }

  new _(this._tree, this._leaves, this._tabSize);

  /// A tree of no runs.
  static final RunTree empty = RunTree._(const [_none, _none], 1, 4);

  static const CellRun _none = CellRun.plain(0);

  final List<CellRun> _tree;
  final int _leaves;
  final int _tabSize;

  /// The runs of the chunks before [chunk] composed. O(log chunks).
  CellRun before(int chunk) {
    var acc = _none;
    final right = <CellRun>[];
    var lo = _leaves;
    var hi = _leaves + chunk;
    while (lo < hi) {
      if (lo.isOdd) acc = acc.then(_tree[lo++], _tabSize);
      if (hi.isOdd) right.add(_tree[--hi]);
      lo >>= 1;
      hi >>= 1;
    }
    for (final run in right.reversed) {
      acc = acc.then(run, _tabSize);
    }
    return acc;
  }
}
