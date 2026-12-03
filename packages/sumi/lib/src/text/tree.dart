import 'dart:math';
import 'dart:typed_data';

import 'package:sumi/src/text/long_line.dart';

/// Line entries a leaf is built with.
const int leafTarget = 64;

/// The fewest entries a leaf other than a lone root holds.
const int leafMin = 16;

/// The most entries a leaf holds.
const int leafMax = 128;

/// Children a branch is built with, and the most it holds.
const int branchMax = 32;

/// The fewest children a branch other than the root holds.
const int branchMin = 8;

/// The stored form of `LineEnding.lf` (the index of the enum value).
const int lfCode = 0;

/// The stored form of `LineEnding.crlf`.
const int crlfCode = 1;

/// A node of a document's line tree (A.2.2). Every line entry counts one
/// unit for its break, the document's last line too (a break it does not
/// have, stored as `lf`), so a document's length is its root's less one.
sealed class TreeNode {
  /// Lines under the node.
  int get lineCount;

  /// UTF-16 units under the node, one a line for its break.
  int get length;

  /// Lines under the node whose break is `\r\n`.
  int get crlfCount;

  /// The longest line under the node.
  int get maxLength;

  /// Leaves under the node.
  int get leafCount;

  /// Levels from the node down to its leaves, a leaf being 1.
  int get height;
}

/// Up to [leafMax] line entries ([String] or [LongLine]) and their breaks.
final class TreeLeaf extends TreeNode {
  /// A leaf of [entries] with breaks [endings] (codes, one an entry),
  /// owning [entries].
  factory(List<Object> entries, List<int> endings) {
    var length = entries.length;
    var maxLength = 0;
    var crlf = 0;
    for (var i = 0; i < entries.length; i++) {
      final n = entryLength(entries[i]);
      length += n;
      if (n > maxLength) maxLength = n;
      if (endings[i] == crlfCode) crlf++;
    }
    final uniform = endings.isEmpty ? lfCode : endings.first;
    final mixed = crlf != 0 && crlf != entries.length;
    return TreeLeaf._(
      entries,
      uniform,
      mixed ? Uint8List.fromList(endings) : null,
      length,
      crlf,
      maxLength,
    );
  }

  new _(
    this.entries,
    this._uniform,
    this._endings,
    this.length,
    this.crlfCount,
    this.maxLength,
  );

  /// The line entries in order; never handed out of the package.
  final List<Object> entries;

  final int _uniform;
  final Uint8List? _endings;

  @override
  final int length;

  @override
  final int crlfCount;

  @override
  final int maxLength;

  @override
  int get lineCount => entries.length;

  @override
  int get leafCount => 1;

  @override
  int get height => 1;

  /// Entry [index]'s break code.
  int endingAt(int index) => _endings?[index] ?? _uniform;

  /// Every entry's break code, in order.
  List<int> get endingCodes =>
      _endings ?? List.filled(entries.length, _uniform);
}

/// [branchMin] to [branchMax] children of one height, with prefix sums of
/// their lines and lengths for binary search.
final class TreeBranch extends TreeNode {
  /// A branch over [children], which it owns.
  factory(List<TreeNode> children) {
    final lineEnds = Int32List(children.length);
    final lengthEnds = Int32List(children.length);
    var lines = 0;
    var length = 0;
    var crlf = 0;
    var maxLength = 0;
    var leaves = 0;
    for (var i = 0; i < children.length; i++) {
      final c = children[i];
      lineEnds[i] = lines += c.lineCount;
      lengthEnds[i] = length += c.length;
      crlf += c.crlfCount;
      maxLength = max(maxLength, c.maxLength);
      leaves += c.leafCount;
    }
    return TreeBranch._(
      children,
      lineEnds,
      lengthEnds,
      crlf,
      maxLength,
      leaves,
    );
  }

  new _(
    this.children,
    this.lineEnds,
    this.lengthEnds,
    this.crlfCount,
    this.maxLength,
    this.leafCount,
  );

  /// The children in order.
  final List<TreeNode> children;

  /// Lines up to and including each child.
  final Int32List lineEnds;

  /// Units up to and including each child.
  final Int32List lengthEnds;

  @override
  final int crlfCount;

  @override
  final int maxLength;

  @override
  final int leafCount;

  @override
  int get lineCount => lineEnds.last;

  @override
  int get length => lengthEnds.last;

  @override
  int get height => children.first.height + 1;

  /// Where child [index]'s lines start.
  int lineStartOf(int index) => index == 0 ? 0 : lineEnds[index - 1];

  /// Where child [index]'s units start.
  int offsetOf(int index) => index == 0 ? 0 : lengthEnds[index - 1];

  /// The child holding line [line] (`line < lineCount`).
  int childAtLine(int line) => _firstAbove(lineEnds, line);

  /// The child holding unit [offset] (`offset < length`).
  int childAtOffset(int offset) => _firstAbove(lengthEnds, offset);
}

/// The first index whose value is above [x].
int _firstAbove(Int32List ends, int x) {
  var lo = 0;
  var hi = ends.length - 1;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (ends[mid] > x) {
      hi = mid;
    } else {
      lo = mid + 1;
    }
  }
  return lo;
}

/// A tree of [entries] with break codes [endings] (one an entry, at least
/// one entry): leaves of [leafTarget], branches of [branchMax].
TreeNode buildTree(List<Object> entries, List<int> endings) {
  var level = <TreeNode>[
    for (final (from, to) in evenSpans(entries.length, leafTarget))
      TreeLeaf(entries.sublist(from, to), endings.sublist(from, to)),
  ];
  while (level.length > 1) {
    level = groupBranches(level);
  }
  return level.single;
}

/// [n] items in even runs of at most [most], as `(from, to)` pairs.
Iterable<(int, int)> evenSpans(int n, int most) sync* {
  final runs = max(1, (n + most - 1) ~/ most);
  for (var i = 0; i < runs; i++) {
    yield (n * i ~/ runs, n * (i + 1) ~/ runs);
  }
}

/// [nodes] under even branches of at most [branchMax] children.
List<TreeNode> groupBranches(List<TreeNode> nodes) => [
  for (final (from, to) in evenSpans(nodes.length, branchMax))
    TreeBranch(nodes.sublist(from, to)),
];

/// Where line [line] is under [root]: its leaf, its index in the leaf,
/// and the leaf's first line and first offset.
({TreeLeaf leaf, int index, int firstLine, int offset}) findLine(
  TreeNode root,
  int line,
) {
  var node = root;
  var first = 0;
  var offset = 0;
  while (node is TreeBranch) {
    final i = node.childAtLine(line - first);
    first += node.lineStartOf(i);
    offset += node.offsetOf(i);
    node = node.children[i];
  }
  final leaf = node as TreeLeaf;
  return (leaf: leaf, index: line - first, firstLine: first, offset: offset);
}

/// Where unit [offset] is under [root] (an offset on a break belongs to
/// the line before it): its line, the line's leaf and index there, and
/// the line's first offset.
({TreeLeaf leaf, int index, int line, int lineStart}) findOffset(
  TreeNode root,
  int offset,
) {
  var node = root;
  var first = 0;
  var start = 0;
  while (node is TreeBranch) {
    final i = node.childAtOffset(offset - start);
    first += node.lineStartOf(i);
    start += node.offsetOf(i);
    node = node.children[i];
  }
  final leaf = node as TreeLeaf;
  var i = 0;
  for (; ; i++) {
    final next = start + entryLength(leaf.entries[i]) + 1;
    if (offset < next || i == leaf.entries.length - 1) break;
    start = next;
  }
  return (leaf: leaf, index: i, line: first + i, lineStart: start);
}

/// The leaves of [node] in order from the one holding line [line].
Iterable<TreeLeaf> leavesFrom(TreeNode node, [int line = 0]) sync* {
  switch (node) {
    case TreeLeaf():
      yield node;
    case TreeBranch(:final children):
      final first = line == 0 ? 0 : node.childAtLine(line);
      for (var i = first; i < children.length; i++) {
        yield* leavesFrom(
          children[i],
          i == first ? line - node.lineStartOf(i) : 0,
        );
      }
  }
}

/// Null when [root]'s leaves hold [leafMin] to [leafMax] entries and its
/// branches [branchMin] to [branchMax] children (a lone root leaf may
/// hold fewer, a root branch at least 2), with every leaf at one depth;
/// else the first node out of bounds.
String? shapeError(TreeNode root) {
  String? check(TreeNode node, int depth, {required bool isRoot}) {
    switch (node) {
      case TreeLeaf(:final entries):
        if (depth != root.height) return 'leaf at depth $depth';
        if (entries.isEmpty) return 'empty leaf';
        if (entries.length > leafMax || (!isRoot && entries.length < leafMin)) {
          return 'leaf of ${entries.length} entries at depth $depth';
        }
      case TreeBranch(:final children):
        final least = isRoot ? 2 : branchMin;
        if (children.length > branchMax || children.length < least) {
          return 'branch of ${children.length} children at depth $depth';
        }
        for (final c in children) {
          final error = check(c, depth + 1, isRoot: false);
          if (error != null) return error;
        }
    }
    return null;
  }

  return check(root, 1, isRoot: true);
}
