// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sumi/src/stats.dart';

/// A max segment tree over the row index's blocks (A.9): each leaf a
/// block's widest line in pixels, the root the widest of all, read in
/// O(1). Element writes count in CoreStats.indexWrites.
final class MaxTree {
  /// A tree over [values]: every node written once.
  factory build(List<double> values) {
    var size = 1;
    while (size < values.length) {
      size *= 2;
    }
    final tree = Float64List(2 * size);
    for (var i = 0; i < values.length; i++) {
      tree[size + i] = values[i];
    }
    for (var i = size - 1; i > 0; i--) {
      tree[i] = math.max(tree[2 * i], tree[2 * i + 1]);
    }
    CoreStats.indexWrites += values.length + size - 1;
    return MaxTree._(tree, size);
  }

  new _(this._tree, this._size);

  final Float64List _tree;
  final int _size;

  /// Leaves in the tree.
  int get length => _size;

  /// The widest leaf.
  double get root => _tree[1];

  /// Sets leaf [index] to [value]: at most ⌈log2 length⌉ + 1 writes, fewer
  /// when an ancestor already holds the same maximum.
  void set(int index, double value) {
    var i = _size + index;
    if (_tree[i] == value) return;
    _tree[i] = value;
    CoreStats.indexWrites++;
    while (i > 1) {
      i >>= 1;
      final next = math.max(_tree[2 * i], _tree[2 * i + 1]);
      if (_tree[i] == next) return;
      _tree[i] = next;
      CoreStats.indexWrites++;
    }
  }
}
