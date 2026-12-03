// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:typed_data';

import 'package:sumi/src/stats.dart';

/// A Fenwick tree of non-negative counts over [length] slots (A.9): the
/// row index's block sums and a long line's chunk rows. Element writes
/// count in CoreStats.indexWrites, element reads in indexReads.
final class Fenwick {
  /// A tree over [values], each element written once.
  factory build(List<int> values) {
    final n = values.length;
    final tree = Int32List(n + 1);
    final prefix = List<int>.filled(n + 1, 0);
    for (var i = 1; i <= n; i++) {
      prefix[i] = prefix[i - 1] + values[i - 1];
      tree[i] = prefix[i] - prefix[i - (i & -i)];
    }
    CoreStats.indexWrites += n;
    var top = 1;
    while (top * 2 <= n) {
      top *= 2;
    }
    return Fenwick._(tree, n == 0 ? 0 : top);
  }

  new _(this._tree, this._top);

  final Int32List _tree;

  /// The largest power of two at most [length] (0 when empty).
  final int _top;

  /// Slots in the tree.
  int get length => _tree.length - 1;

  /// Adds [delta] to slot [index]: at most ⌈log2(length + 1)⌉ writes.
  void add(int index, int delta) {
    if (delta == 0) return;
    for (var i = index + 1; i < _tree.length; i += i & -i) {
      _tree[i] += delta;
      CoreStats.indexWrites++;
    }
  }

  /// The sum of slots before [index].
  int prefix(int index) {
    var sum = 0;
    for (var i = index; i > 0; i -= i & -i) {
      sum += _tree[i];
      CoreStats.indexReads++;
    }
    return sum;
  }

  /// The slot holding position [target] (0 <= target < the total) and the
  /// position within it: the first slot whose running sum passes
  /// [target], so a slot of 0 is never answered.
  ({int index, int offset}) find(int target) {
    var at = 0;
    var left = target;
    for (var step = _top; step > 0; step >>= 1) {
      final next = at + step;
      if (next < _tree.length) {
        CoreStats.indexReads++;
        if (_tree[next] <= left) {
          at = next;
          left -= _tree[next];
        }
      }
    }
    return (index: at, offset: left);
  }
}

/// A Fenwick tree of non-negative widths in pixels over [length] slots: a
/// long line's chunk widths unwrapped, so a chunk's x and the chunk under
/// an x are O(log chunks) (B.2.6). Counted as [Fenwick] is.
final class WidthTree {
  /// A tree over [values], each element written once.
  factory build(List<double> values) {
    final n = values.length;
    final tree = Float64List(n + 1);
    final prefix = Float64List(n + 1);
    for (var i = 1; i <= n; i++) {
      prefix[i] = prefix[i - 1] + values[i - 1];
      tree[i] = prefix[i] - prefix[i - (i & -i)];
    }
    CoreStats.indexWrites += n;
    var top = 1;
    while (top * 2 <= n) {
      top *= 2;
    }
    return WidthTree._(tree, n == 0 ? 0 : top);
  }

  new _(this._tree, this._top);

  final Float64List _tree;
  final int _top;

  /// Slots in the tree.
  int get length => _tree.length - 1;

  /// Adds [delta] to slot [index].
  void add(int index, double delta) {
    if (delta == 0) return;
    for (var i = index + 1; i < _tree.length; i += i & -i) {
      _tree[i] += delta;
      CoreStats.indexWrites++;
    }
  }

  /// The sum of slots before [index].
  double prefix(int index) {
    var sum = 0.0;
    for (var i = index; i > 0; i -= i & -i) {
      sum += _tree[i];
      CoreStats.indexReads++;
    }
    return sum;
  }

  /// The first slot whose running sum passes [x]: 0 for an [x] before
  /// the start, the last slot for one past the end.
  int find(double x) {
    if (length == 0) return 0;
    var at = 0;
    var left = x;
    for (var step = _top; step > 0; step >>= 1) {
      final next = at + step;
      if (next < _tree.length) {
        CoreStats.indexReads++;
        if (_tree[next] <= left) {
          at = next;
          left -= _tree[next];
        }
      }
    }
    return at < length ? at : length - 1;
  }
}
