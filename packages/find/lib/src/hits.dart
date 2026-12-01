part of '../find.dart';

/// Where a search goes on from: a hit's segment and its start there.
typedef Spot = ({int segment, int start});

/// Hits in a haystack's segments, in its order: each its segment (from 0)
/// and its characters there, packed three numbers apiece, with no object
/// or string for each.
final class PackedHits {
  /// None yet.
  new();

  /// Of [at], packed as `_at` is.
  new _of(Iterable<int> at) {
    _at.addAll(at);
  }

  final List<int> _at = []; // segment, start, end, segment, start, end…

  /// How many there are.
  int get length => _at.length ~/ 3;

  /// Whether there are none.
  bool get isEmpty => _at.isEmpty;

  /// Hit [i]'s segment.
  int segment(int i) => _at[i * 3];

  /// Where hit [i] starts in its segment.
  int start(int i) => _at[i * 3 + 1];

  /// Where hit [i] ends in its segment.
  int end(int i) => _at[i * 3 + 2];

  void _add(int segment, int start, int end) =>
      _at.addAll([segment, start, end]);

  /// The hit in [segment] from [start], or -1: a binary search, as they're
  /// in order.
  int indexOf(int segment, int start) {
    var (lo, hi) = (0, length - 1);
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final c = this.segment(mid) != segment
          ? this.segment(mid).compareTo(segment)
          : this.start(mid).compareTo(start);
      if (c == 0) return mid;
      if (c < 0) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return -1;
  }

  /// The hits in the segments before [segment], as a list of their own.
  PackedHits before(int segment) {
    var (lo, hi) = (0, length);
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (this.segment(mid) < segment) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return PackedHits._of(_at.take(lo * 3));
  }

  /// A key for each hit, made only when read ([LazyKeys]): [key] of its
  /// segment and start.
  List<String> keys(String Function(int segment, int start) key) =>
      LazyKeys(length, (i) => key(segment(i), start(i)));
}

/// A find's keys for its hits, each made only when read: [length] of
/// them, the one at `i` its key function's; read only. The app's finds
/// still name their hits by strings; this stands in for a list of them
/// until the last view reads packed hits.
final class LazyKeys extends ListBase<String> {
  /// So many keys, the one at `i` the function's.
  new(this._length, this._key);

  final int _length;
  final String Function(int i) _key;

  @override
  int get length => _length;

  @override
  set length(int n) => throw UnsupportedError('read only');

  @override
  String operator [](int i) => _key(RangeError.checkValidIndex(i, this));

  @override
  void operator []=(int i, String key) => throw UnsupportedError('read only');
}
