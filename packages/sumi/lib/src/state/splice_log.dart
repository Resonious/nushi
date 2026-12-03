import 'dart:collection';

import 'package:sumi/src/change/splices.dart';

/// Internal: the line splices of each recent version, so a result computed
/// on an older snapshot (a fold scan, cells, a host's fold ranges) moves
/// to the current lines without the old document (A.11.3, A.13). Keeps as
/// many versions as `ChangeLog`.
final class SpliceLog {
  /// A log keeping the last [keep] versions.
  new({this.keep = 256});

  /// Versions kept.
  final int keep;

  final ListQueue<LineSplices> _list = ListQueue();
  int _latest = 0;

  /// Records [splices] taking the document from [version] - 1 to
  /// [version].
  void add(int version, LineSplices splices) {
    if (_list.isNotEmpty && version != _latest + 1) _list.clear();
    _list.addLast(splices);
    _latest = version;
    while (_list.length > keep) {
      _list.removeFirst();
    }
  }

  /// The splices from [version] to the latest, oldest first; empty at the
  /// latest; null when [version] is older than kept.
  List<LineSplices>? since(int version) {
    final back = _latest - version;
    if (back < 0 || back > _list.length) return null;
    return _list.skip(_list.length - back).toList();
  }
}

/// [line] through each of [hops] in turn; -1 once a splice replaced it.
int mapLineThrough(List<LineSplices> hops, int line) {
  var at = line;
  for (final s in hops) {
    at = s.mapLine(at);
    if (at < 0) return -1;
  }
  return at;
}

/// The line of the version before [hops] that became [line] of the
/// version after them; -1 when one of them replaced it.
int unmapLineThrough(List<LineSplices> hops, int line) {
  var at = line;
  for (final hop in hops.reversed) {
    var delta = 0;
    for (final s in hop.list) {
      final start = s.fromLine + delta;
      if (at < start) break;
      if (at < start + s.newCount) return -1;
      delta += s.newCount - s.oldCount;
    }
    at -= delta;
  }
  return at;
}
