import 'dart:collection';

import 'package:sumi/src/change/change_set.dart';

/// The composed changes since a recent version, for results computed on an
/// older snapshot (A.11.3). Internal: `CodeModel` keeps one.
final class ChangeLog {
  /// A log keeping the last [keep] versions' changes.
  new({this.keep = 256});

  /// Versions kept.
  final int keep;

  final _sets = ListQueue<ChangeSet>();
  int _latest = 0;

  /// Records [changes] taking the document from [version] - 1 to
  /// [version]. A version that does not follow the last one starts the log
  /// again.
  void add(int version, ChangeSet changes) {
    if (_sets.isNotEmpty && version != _latest + 1) _sets.clear();
    _sets.addLast(changes);
    _latest = version;
    while (_sets.length > keep) {
      _sets.removeFirst();
    }
  }

  /// Changes from [version] to the latest (empty when [version] is the
  /// latest); null when [version] is older than kept.
  ChangeSet? since(int version) {
    final back = _latest - version;
    if (_sets.isEmpty || back < 0 || back > _sets.length) return null;
    if (back == 0) return ChangeSet.empty(_sets.last.lengthAfter);
    ChangeSet? out;
    for (var i = _sets.length - back; i < _sets.length; i++) {
      final set = _sets.elementAt(i);
      out = out == null ? set : out.compose(set);
    }
    return out;
  }
}
