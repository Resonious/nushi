import 'package:meta/meta.dart';

/// Line-level summary of one change: which old lines were replaced by how
/// many new ones.
@immutable
final class LineSplice {
  /// [oldCount] lines from [fromLine] became [newCount] lines.
  const new(this.fromLine, this.oldCount, this.newCount);

  /// First old line touched.
  final int fromLine;

  /// Old lines replaced (at least 1: a change inside one line replaces
  /// that line).
  final int oldCount;

  /// New lines in their place.
  final int newCount;

  @override
  bool operator ==(Object other) =>
      other is LineSplice &&
      other.fromLine == fromLine &&
      other.oldCount == oldCount &&
      other.newCount == newCount;

  @override
  int get hashCode => Object.hash(fromLine, oldCount, newCount);

  @override
  String toString() => 'LineSplice($fromLine, $oldCount, $newCount)';
}

/// The sorted, merged [LineSplice]s of one change set, with a line map
/// (A.3.2): the one rule every line-indexed side table shifts by.
@immutable
final class LineSplices {
  /// Splices sorted by [LineSplice.fromLine], merged where they touch or
  /// share a line; built by `ChangeSet.splices`.
  @internal
  new(List<LineSplice> list)
    : list = List.unmodifiable(list),
      _deltas = _runningDeltas(list);

  /// No splice: an empty or ending-only change.
  static final LineSplices none = LineSplices(const []);

  /// The splices, ascending.
  final List<LineSplice> list;

  /// The net line change through each splice, its own included.
  final List<int> _deltas;

  static List<int> _runningDeltas(List<LineSplice> list) {
    var d = 0;
    return List.unmodifiable([
      for (final s in list) d += s.newCount - s.oldCount,
    ]);
  }

  /// First old line touched, or -1 when none.
  int get firstLine => list.isEmpty ? -1 : list.first.fromLine;

  /// [line] (old, untouched) in the new document; -1 when inside a splice.
  /// O(log splices).
  int mapLine(int line) {
    var lo = 0;
    var hi = list.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (list[mid].fromLine <= line) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo == 0) return line;
    final s = list[lo - 1];
    if (line < s.fromLine + s.oldCount) return -1;
    return line + _deltas[lo - 1];
  }

  /// Net change in line count.
  int get delta => _deltas.isEmpty ? 0 : _deltas.last;
}
