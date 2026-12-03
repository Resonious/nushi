// CoreStats is for tests only; counting is its one use here.
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:typed_data';

import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/stats.dart';

/// The most entries a block holds.
const int spanBlockSize = 64;

/// One span: a header line, a last line and what goes with it.
typedef Span<P> = ({int header, int last, P data});

/// Decides a span a splice touches, given in old lines: its new span, or
/// null to drop it.
typedef SpanDecide<P> = Span<P>? Function(int header, int last, P data);

/// Up to [spanBlockSize] spans, lines kept relative to the block's shift.
final class _Block<P> {
  new(this.headers, this.lasts, this.data) : maxLast = _max(lasts);

  final Int32List headers;
  final Int32List lasts;
  final List<P> data;
  final int maxLast;

  int get length => headers.length;

  static int _max(Int32List values) {
    var m = -1 << 30;
    for (final v in values) {
      if (v > m) m = v;
    }
    return m;
  }
}

/// Spans sorted by header, nested or disjoint, at most one per header,
/// stored in sorted blocks of at most [spanBlockSize] with a Fenwick tree
/// over the blocks' line deltas, so a splice shifts what follows it in
/// O(log blocks) (A.8.1, A.8.4). Immutable: [map] shares every block it
/// does not touch.
final class SpanBlocks<P> {
  new _(this._blocks, this._tree, this._starts);

  /// Spans from ascending [spans], which must be nested or disjoint.
  factory fromSorted(List<Span<P>> spans) {
    final blocks = <_Block<P>>[];
    for (var i = 0; i < spans.length; i += spanBlockSize) {
      final end = i + spanBlockSize < spans.length
          ? i + spanBlockSize
          : spans.length;
      final part = spans.sublist(i, end);
      blocks.add(
        _Block(
          Int32List.fromList([for (final s in part) s.header]),
          Int32List.fromList([for (final s in part) s.last]),
          [for (final s in part) s.data],
        ),
      );
    }
    return SpanBlocks._(
      blocks,
      Int32List(blocks.length + 1),
      _startsOf(blocks),
    );
  }

  final List<_Block<P>> _blocks;

  /// Fenwick tree (1-based) over each block's line delta.
  final Int32List _tree;

  /// The index of each block's first span, and the total last.
  final Int32List _starts;

  /// The number of spans.
  int get length => _starts[_blocks.length];

  /// The header of span [i].
  int header(int i) {
    final b = _blockOf(i);
    return _blocks[b].headers[i - _starts[b]] + _shift(_tree, b);
  }

  /// The last line of span [i].
  int last(int i) {
    final b = _blockOf(i);
    return _blocks[b].lasts[i - _starts[b]] + _shift(_tree, b);
  }

  /// The data of span [i].
  P data(int i) {
    final b = _blockOf(i);
    return _blocks[b].data[i - _starts[b]];
  }

  /// Every span, ascending.
  Iterable<Span<P>> get spans sync* {
    for (var b = 0; b < _blocks.length; b++) {
      final block = _blocks[b];
      final shift = _shift(_tree, b);
      for (var k = 0; k < block.length; k++) {
        yield (
          header: block.headers[k] + shift,
          last: block.lasts[k] + shift,
          data: block.data[k],
        );
      }
    }
  }

  /// The index of the span whose header is [line], or -1. O(log n).
  int indexOfHeader(int line) {
    final i = lastAtOrBefore(line);
    return i >= 0 && header(i) == line ? i : -1;
  }

  /// The index of the last span whose header is at most [line], or -1.
  int lastAtOrBefore(int line) {
    var lo = 0;
    var hi = _blocks.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_blocks[mid].headers[0] + _shift(_tree, mid) <= line) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo == 0) return -1;
    final b = lo - 1;
    final block = _blocks[b];
    final target = line - _shift(_tree, b);
    var l = 0;
    var h = block.length;
    while (l < h) {
      final mid = (l + h) >> 1;
      if (block.headers[mid] <= target) {
        l = mid + 1;
      } else {
        h = mid;
      }
    }
    return _starts[b] + l - 1;
  }

  /// The indices of the spans holding [line] (`header <= line <= last`,
  /// or `header < line` when [hidden]), innermost first. Blocks whose
  /// spans all end above [line] are skipped whole.
  List<int> holding(int line, {required bool hidden, bool all = true}) {
    final out = <int>[];
    final from = lastAtOrBefore(hidden ? line - 1 : line);
    if (from < 0) return out;
    var b = _blockOf(from);
    var k = from - _starts[b];
    while (b >= 0) {
      final block = _blocks[b];
      final target = line - _shift(_tree, b);
      if (block.maxLast >= target) {
        for (; k >= 0; k--) {
          if (block.lasts[k] >= target) {
            out.add(_starts[b] + k);
            if (!all) return out;
          }
        }
      }
      b--;
      if (b >= 0) k = _blocks[b].length - 1;
    }
    return out;
  }

  /// Shifted through [splices] (old lines); a span a splice touches
  /// (its lines `header .. last + reach` meet the splice's old lines) goes
  /// to [decide] once, with its old lines. Counts each block rebuilt and
  /// each Fenwick node written in CoreStats.foldBlocksMapped.
  SpanBlocks<P> map(
    LineSplices splices, {
    required int reach,
    required SpanDecide<P> decide,
  }) {
    if (splices.list.isEmpty || _blocks.isEmpty) return this;
    final list = splices.list;
    final touched = <int>{};
    final affected = <int>{};
    final adds = <(int, int)>[];
    for (final s in list) {
      final end = s.fromLine + s.oldCount;
      for (final i in holding(s.fromLine - reach, hidden: false)) {
        affected.add(i);
        touched.add(_blockOf(i));
      }
      var i = lastAtOrBefore(s.fromLine - reach) + 1;
      while (i < length && header(i) < end) {
        affected.add(i);
        touched.add(_blockOf(i));
        i++;
      }
      if (i < length) {
        final b = _blockOf(i);
        if (i > _starts[b]) touched.add(b);
        final next = i > _starts[b] ? b + 1 : b;
        adds.add((next, s.newCount - s.oldCount));
      }
    }

    final tree = Int32List.fromList(_tree);
    for (final (b, d) in adds) {
      if (d == 0) continue;
      for (var n = b + 1; n < tree.length; n += n & -n) {
        tree[n] += d;
        CoreStats.foldBlocksMapped++;
      }
    }

    final ends = [for (final s in list) s.fromLine + s.oldCount];
    final deltas = <int>[];
    var running = 0;
    for (final s in list) {
      deltas.add(running += s.newCount - s.oldCount);
    }
    int shiftAt(int line) {
      var lo = 0;
      var hi = ends.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (ends[mid] <= line) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      return lo == 0 ? 0 : deltas[lo - 1];
    }

    final blocks = List.of(_blocks);
    var emptied = false;
    for (final b in touched) {
      CoreStats.foldBlocksMapped++;
      final block = _blocks[b];
      final oldShift = _shift(_tree, b);
      final newShift = _shift(tree, b);
      final headers = <int>[];
      final lasts = <int>[];
      final data = <P>[];
      for (var k = 0; k < block.length; k++) {
        final h = block.headers[k] + oldShift;
        final l = block.lasts[k] + oldShift;
        Span<P>? span;
        if (affected.contains(_starts[b] + k)) {
          span = decide(h, l, block.data[k]);
        } else {
          final d = shiftAt(h);
          span = (header: h + d, last: l + d, data: block.data[k]);
        }
        if (span == null) continue;
        final stored = span.header - newShift;
        if (headers.isNotEmpty && stored <= headers.last) continue;
        headers.add(stored);
        lasts.add(span.last - newShift);
        data.add(span.data);
      }
      emptied |= headers.isEmpty;
      blocks[b] = _Block(
        Int32List.fromList(headers),
        Int32List.fromList(lasts),
        data,
      );
    }
    if (!emptied) return SpanBlocks._(blocks, tree, _startsOf(blocks));
    return _compact(blocks, tree);
  }

  /// [blocks] without the empty ones, the tree rebuilt over the shifts
  /// the others keep.
  static SpanBlocks<P> _compact<P>(List<_Block<P>> blocks, Int32List tree) {
    final kept = <_Block<P>>[];
    final shifts = <int>[];
    for (var b = 0; b < blocks.length; b++) {
      if (blocks[b].length == 0) continue;
      kept.add(blocks[b]);
      shifts.add(_shift(tree, b));
    }
    final rebuilt = Int32List(kept.length + 1);
    for (var b = 0; b < kept.length; b++) {
      rebuilt[b + 1] = shifts[b] - (b == 0 ? 0 : shifts[b - 1]);
    }
    for (var n = 1; n < rebuilt.length; n++) {
      final parent = n + (n & -n);
      if (parent < rebuilt.length) rebuilt[parent] += rebuilt[n];
    }
    return SpanBlocks._(kept, rebuilt, _startsOf(kept));
  }

  int _blockOf(int i) {
    RangeError.checkValueInInterval(i, 0, length - 1, 'index');
    var lo = 0;
    var hi = _blocks.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_starts[mid] <= i) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo - 1;
  }

  static int _shift(Int32List tree, int b) {
    var s = 0;
    for (var n = b + 1; n > 0; n -= n & -n) {
      s += tree[n];
    }
    return s;
  }

  static Int32List _startsOf<P>(List<_Block<P>> blocks) {
    final starts = Int32List(blocks.length + 1);
    for (var b = 0; b < blocks.length; b++) {
      starts[b + 1] = starts[b] + blocks[b].length;
    }
    return starts;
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
