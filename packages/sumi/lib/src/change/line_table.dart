// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:typed_data';

import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/display/row_blocks.dart';
import 'package:sumi/src/stats.dart';

/// A per-line side table in blocks (A.3.2): blocks of 32 to 128 lines
/// (target 64) holding the values, with a Fenwick tree over the blocks'
/// line counts, the shape of `RowIndex`. A splice rewrites only the blocks
/// it touches: at most 3 × 128 + 2b writes (CoreStats.sideTableWrites),
/// plus 2B on a block split or merge. Internal: `CodeModel` keeps a
/// registry of them (`registerTable`) and shifts each on every dispatch.
final class LineTable<T> {
  /// A table of [lineCount] lines, each [fill]; [carry], when given, keeps
  /// a value through a splice that replaces one line with one.
  new(int lineCount, this.fill, {this.carry}) {
    _build(List.filled(lineCount, fill));
  }

  /// The value new lines take when a splice adds them.
  final T fill;

  /// The value a line replaced by one line takes, from its old value (an
  /// edit inside the line); null: [fill], as for any splice.
  final T Function(T old)? carry;

  List<List<T>> _blocks = [];
  Int32List _tree = Int32List(1);
  int _lineCount = 0;

  /// Lines in the table: the document's line count after every splice.
  int get lineCount => _lineCount;

  /// Blocks in the table (the B of A.3.2's bound).
  int get debugBlockCount => _blocks.length;

  /// Line [line]'s value. O(log B).
  T operator [](int line) {
    final (block, offset) = _locate(line);
    return _blocks[block][offset];
  }

  /// Sets line [line]'s value. O(log B); one write.
  void operator []=(int line, T value) {
    final (block, offset) = _locate(line);
    _blocks[block][offset] = value;
  }

  /// Shifts the table through [splices]: untouched lines keep their values
  /// at their mapped lines, each splice's new lines take [fill] (or
  /// [carry]'s value, for one line replaced by one).
  void applySplices(LineSplices splices) {
    // Last first, so each splice's old line numbers still hold.
    for (final s in splices.list.reversed) {
      _splice(s.fromLine, s.oldCount, s.newCount);
    }
  }

  /// Replaces every value with [values] (one a line; its length becomes
  /// [lineCount]), rebuilding the blocks. O(n).
  void replaceAll(Iterable<T> values) => _build(values.toList());

  void _build(List<T> values) {
    _lineCount = values.length;
    var at = 0;
    _blocks = [
      for (final size in blockSizes(values.length))
        values.sublist(at, at += size),
    ];
    _rebuildTree();
  }

  /// Old lines [from] to `from + oldCount` become [newCount] lines of
  /// [fill].
  void _splice(int from, int oldCount, int newCount) {
    if (_blocks.isEmpty) {
      _build(List.filled(newCount, fill));
      return;
    }
    final end = from + oldCount;
    final (b0, o0) = _locate(from, end: true);
    final (b1, o1) = _locate(end, end: true);
    final keep = carry;
    final fills = keep != null && oldCount == 1 && newCount == 1
        ? [keep(_blocks[b0][o0])]
        : List.filled(newCount, fill);
    _lineCount += newCount - oldCount;
    if (b0 == b1) {
      final block = _blocks[b0]..replaceRange(o0, o1, fills);
      CoreStats.sideTableWrites += block.length - o0;
      if (!_settle(b0, b0)) _add(b0, newCount - oldCount);
      return;
    }
    final first = _blocks[b0];
    final last = _blocks[b1];
    final firstDelta = o0 + newCount - first.length;
    first
      ..removeRange(o0, first.length)
      ..addAll(fills);
    last.removeRange(0, o1);
    CoreStats.sideTableWrites += newCount + last.length;
    if (b1 > b0 + 1) {
      _blocks.removeRange(b0 + 1, b1);
      _settle(b0, b0 + 1);
      _rebuildTree();
      return;
    }
    if (!_settle(b0, b1)) {
      _add(b0, firstDelta);
      _add(b1, -o1);
    }
  }

  /// Splits, merges or drops blocks [from] to [to] that left 32 to 128
  /// lines; true when the blocks changed, with the tree rebuilt.
  bool _settle(int from, int to) {
    var changed = false;
    for (var i = to; i >= from && i < _blocks.length; i--) {
      final lone = _blocks.length == 1;
      final b = _blocks[i];
      if (b.isEmpty && !lone) {
        _blocks.removeAt(i);
        changed = true;
      } else if (b.length < blockMin && !lone) {
        final j = i + 1 < _blocks.length ? i + 1 : i - 1;
        final lo = i < j ? i : j;
        final merged = [..._blocks[lo], ..._blocks[lo + 1]];
        _blocks.replaceRange(lo, lo + 2, _split(merged));
        changed = true;
      } else if (b.length > blockMax) {
        _blocks.replaceRange(i, i + 1, _split(b));
        changed = true;
      }
    }
    if (changed) _rebuildTree();
    return changed;
  }

  List<List<T>> _split(List<T> values) {
    var at = 0;
    return [
      for (final size in blockSizes(values.length))
        values.sublist(at, at += size),
    ];
  }

  /// The block holding [line] and the line's slot in it; with [end], the
  /// line count itself answers the last block's end.
  (int, int) _locate(int line, {bool end = false}) {
    if (line < 0 || line > _lineCount || (line == _lineCount && !end)) {
      throw RangeError.range(line, 0, _lineCount - 1, 'line');
    }
    if (line == _lineCount) {
      return (_blocks.length - 1, _blocks.last.length);
    }
    var at = 0;
    var left = line;
    var step = 1;
    while (step * 2 < _tree.length) {
      step *= 2;
    }
    for (; step > 0; step >>= 1) {
      final next = at + step;
      if (next < _tree.length && _tree[next] <= left) {
        at = next;
        left -= _tree[next];
      }
    }
    return (at, left);
  }

  /// Adds [delta] lines to block [index]'s count.
  void _add(int index, int delta) {
    if (delta == 0) return;
    for (var i = index + 1; i < _tree.length; i += i & -i) {
      _tree[i] += delta;
      CoreStats.sideTableWrites++;
    }
  }

  void _rebuildTree() {
    final n = _blocks.length;
    final tree = Int32List(n + 1);
    for (var i = 1; i <= n; i++) {
      tree[i] += _blocks[i - 1].length;
      final parent = i + (i & -i);
      if (parent <= n) tree[parent] += tree[i];
    }
    CoreStats.sideTableWrites += n;
    _tree = tree;
  }
}
