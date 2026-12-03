// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:math';

import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/tree.dart';

/// [root] with lines [from] to [to] (inclusive) replaced by [entries] with
/// break codes [endings] (at least one). Path copy: only the nodes over
/// those lines are new, every other subtree is shared (TX5); the new
/// nodes' entries and children are counted (CoreStats.nodesCopied).
TreeNode replaceLines(
  TreeNode root,
  int from,
  int to,
  List<Object> entries,
  List<int> endings,
) {
  var level = _fix(_edit(root, from, to + 1, entries, endings));
  while (level.length > 1) {
    level = _fix(_counted(groupBranches(level)));
  }
  var top = level.single;
  while (top is TreeBranch && top.children.length == 1) {
    top = top.children.single;
  }
  return top;
}

/// [node] with lines `[from, to)` replaced by [entries]: nodes of [node]'s
/// height, each in bounds inside, though the outer ones may be under
/// their minimum (the caller merges them).
List<TreeNode> _edit(
  TreeNode node,
  int from,
  int to,
  List<Object> entries,
  List<int> endings,
) {
  switch (node) {
    case TreeLeaf():
      final all = [
        ...node.entries.sublist(0, from),
        ...entries,
        ...node.entries.sublist(to),
      ];
      final codes = node.endingCodes;
      final allEndings = [
        ...codes.sublist(0, from),
        ...endings,
        ...codes.sublist(to),
      ];
      CoreStats.nodesCopied += all.length;
      if (all.length <= leafMax) {
        return all.isEmpty ? const [] : [TreeLeaf(all, allEndings)];
      }
      return [
        for (final (a, b) in evenSpans(all.length, leafTarget))
          TreeLeaf(all.sublist(a, b), allEndings.sublist(a, b)),
      ];
    case TreeBranch(:final children):
      final i = node.childAtLine(from);
      final j = node.childAtLine(to - 1);
      final si = node.lineStartOf(i);
      final sj = node.lineStartOf(j);
      final kids = _fix([
        ...children.sublist(0, i),
        ..._edit(
          children[i],
          from - si,
          min(to, node.lineEnds[i]) - si,
          entries,
          endings,
        ),
        if (j > i) ..._edit(children[j], 0, to - sj, const [], const []),
        ...children.sublist(j + 1),
      ]);
      if (kids.isEmpty) return const [];
      return _counted(groupBranches(kids));
  }
}

/// [branches], their children counted as copied.
List<TreeNode> _counted(List<TreeNode> branches) {
  for (final b in branches) {
    CoreStats.nodesCopied += (b as TreeBranch).children.length;
  }
  return branches;
}

/// Whether [node] holds fewer than a non-root node may.
bool _under(TreeNode node) => switch (node) {
  TreeLeaf() => node.entries.length < leafMin,
  TreeBranch() => node.children.length < branchMin,
};

/// [nodes] (of one height) with each node under its minimum merged with a
/// neighbour, and split in two again when that is over the maximum.
List<TreeNode> _fix(List<TreeNode> nodes) {
  if (nodes.length < 2) return nodes;
  final out = [...nodes];
  var i = 0;
  while (i < out.length && out.length > 1) {
    if (!_under(out[i])) {
      i++;
      continue;
    }
    final at = i + 1 < out.length ? i : i - 1;
    out.replaceRange(at, at + 2, _merge(out[at], out[at + 1]));
    i = at;
  }
  return out;
}

/// [a] and [b] (neighbours of one height) as one node, or two even ones.
List<TreeNode> _merge(TreeNode a, TreeNode b) {
  switch ((a, b)) {
    case (final TreeLeaf a, final TreeLeaf b):
      final entries = [...a.entries, ...b.entries];
      final endings = [...a.endingCodes, ...b.endingCodes];
      CoreStats.nodesCopied += entries.length;
      return [
        for (final (x, y) in evenSpans(entries.length, leafMax))
          TreeLeaf(entries.sublist(x, y), endings.sublist(x, y)),
      ];
    case (final TreeBranch a, final TreeBranch b):
      final children = [...a.children, ...b.children];
      return _counted([
        for (final (x, y) in evenSpans(children.length, branchMax))
          TreeBranch(children.sublist(x, y)),
      ]);
    default:
      throw StateError('nodes of different heights');
  }
}
