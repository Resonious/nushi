// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/long_line.dart';
import 'package:sumi/src/text/tree.dart';

/// Whether [a] and [b] hold the same lines with the same breaks, walking
/// both in parallel: a shared subtree is skipped, aligned branches are
/// compared child by child, and only where the shapes differ are lines
/// compared in order. Builds no string; leaves entered are counted
/// (CoreStats.leafVisits).
bool sameTree(TreeNode a, TreeNode b) {
  if (identical(a, b)) return true;
  if (a.lineCount != b.lineCount ||
      a.length != b.length ||
      a.crlfCount != b.crlfCount) {
    return false;
  }
  switch ((a, b)) {
    case (final TreeBranch x, final TreeBranch y) when _aligned(x, y):
      for (var i = 0; i < x.children.length; i++) {
        if (!sameTree(x.children[i], y.children[i])) return false;
      }
      return true;
    default:
      return _sameLines(a, b);
  }
}

/// Whether [x] and [y] split their lines and units among children alike.
bool _aligned(TreeBranch x, TreeBranch y) {
  if (x.children.length != y.children.length) return false;
  for (var i = 0; i < x.children.length; i++) {
    if (x.lineEnds[i] != y.lineEnds[i] || x.lengthEnds[i] != y.lengthEnds[i]) {
      return false;
    }
  }
  return true;
}

/// Whether [a] and [b] (of equal line counts) hold equal lines and breaks.
bool _sameLines(TreeNode a, TreeNode b) {
  final left = leavesFrom(a).iterator;
  final right = leavesFrom(b).iterator;
  TreeLeaf? x;
  TreeLeaf? y;
  var i = 0;
  var j = 0;
  for (var n = a.lineCount; n > 0; n--) {
    if (x == null || i == x.entries.length) {
      left.moveNext();
      x = left.current;
      i = 0;
      CoreStats.leafVisits++;
    }
    if (y == null || j == y.entries.length) {
      right.moveNext();
      y = right.current;
      j = 0;
      CoreStats.leafVisits++;
    }
    if (x.endingAt(i) != y.endingAt(j) ||
        !_sameEntry(x.entries[i], y.entries[j])) {
      return false;
    }
    i++;
    j++;
  }
  return true;
}

/// Whether two line entries hold the same text, without joining chunks.
bool _sameEntry(Object x, Object y) {
  if (x is String && y is String) return x == y;
  if (entryLength(x) != entryLength(y)) return false;
  final a = entryChunks(x);
  final b = entryChunks(y);
  var i = 0;
  var j = 0;
  var p = 0;
  var q = 0;
  while (i < a.length && j < b.length) {
    if (p == 0 && q == 0 && a[i].length == b[j].length) {
      if (a[i] != b[j]) return false;
      i++;
      j++;
      continue;
    }
    if (a[i].codeUnitAt(p) != b[j].codeUnitAt(q)) return false;
    if (++p == a[i].length) (i, p) = (i + 1, 0);
    if (++q == b[j].length) (j, q) = (j + 1, 0);
  }
  return true;
}

/// Whether [root]'s raw text (each line with its own terminator, the last
/// line with none) equals [raw], given equal lengths: each stored string
/// is matched in place, so nothing is joined.
bool sameRaw(TreeNode root, String raw) {
  var at = 0;
  var line = 0;
  final last = root.lineCount - 1;
  for (final leaf in leavesFrom(root)) {
    CoreStats.leafVisits++;
    for (var i = 0; i < leaf.entries.length; i++, line++) {
      for (final chunk in entryChunks(leaf.entries[i])) {
        if (!raw.startsWith(chunk, at)) return false;
        at += chunk.length;
      }
      if (line == last) break;
      if (leaf.endingAt(i) == crlfCode) {
        if (raw.codeUnitAt(at++) != 0x0D) return false;
      }
      if (raw.codeUnitAt(at++) != 0x0A) return false;
    }
  }
  return at == raw.length;
}
