import 'dart:math';

import 'package:meta/meta.dart';
import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/text/line_ending.dart';

/// [a], then [b] (which applies to [a]'s result), as one set in [a]'s old
/// offsets: CodeMirror 6's compose, walking both sets' sections at once.
///
/// Touching pieces merge into one change. A break keeps the ending its own
/// set gave it: an explicit ending stays explicit, and a dominant one
/// (null) stays null, resolved by the composed set's `apply` against the
/// document it applies to. When one merged change holds breaks of both
/// kinds it is split at a break into changes at the same offset.
@internal
ChangeSet composeSets(ChangeSet a, ChangeSet b) {
  if (a.lengthAfter != b.lengthBefore) {
    throw ArgumentError.value(b, 'next', 'applies to another length');
  }
  final aBreaks = [for (final c in a.textChanges) _breaksOf(c)];
  final endings = _composeEndings(a, b, aBreaks);
  final out = _Builder();
  final x = _Sections(a.textChanges, a.lengthBefore, aBreaks)..next();
  final y = _Sections(b.textChanges, b.lengthBefore, [
    for (final c in b.textChanges) _breaksOf(c),
  ])..next();
  while (true) {
    if (x.spent) {
      x.next();
      continue;
    }
    if (y.spent) {
      y.next();
      continue;
    }
    // What [a] deletes never reaches [b]; what [b] inserts never came
    // from [a].
    if (x.replace && x.del > 0) {
      out.delete(x.del);
      x.del = 0;
      continue;
    }
    if (y.replace && y.insAt < y.ins.length) {
      out.insert(y.ins, y.ends);
      y.insAt = y.ins.length;
      continue;
    }
    if (x.done || y.done) break;
    final n = min(x.replace ? x.ins.length - x.insAt : x.retain, y.available);
    if (!x.replace) {
      if (y.replace) {
        out.delete(n);
      } else {
        out.retain(n);
      }
      x.retain -= n;
    } else {
      final k = countBreaks(x.ins, x.insAt, x.insAt + n);
      if (!y.replace) {
        out.insert(
          x.ins.substring(x.insAt, x.insAt + n),
          x.ends.sublist(x.breakAt, x.breakAt + k),
        );
      }
      x
        ..insAt += n
        ..breakAt += k;
    }
    if (y.replace) {
      y.del -= n;
    } else {
      y.retain -= n;
    }
  }
  return ChangeSet.trusted(
    out.finish(),
    endings,
    a.lengthBefore,
    b.lengthAfter,
  );
}

/// The ending-only changes of [a] then [b], in [a]'s old offsets. An ending
/// [b] sets on a break [a] inserted is written into [aBreaks] instead; [b]
/// wins where both set one break; an ending of [a] on a break [b] deletes
/// is gone.
List<Change> _composeEndings(
  ChangeSet a,
  ChangeSet b,
  List<List<LineEnding?>> aBreaks,
) {
  if (a.endingChanges.isEmpty && b.endingChanges.isEmpty) return const [];
  final byOld = <int, LineEnding>{};
  for (final e in a.endingChanges) {
    final mid = a.mapPos(e.from, assoc: Assoc.after);
    final gone = b.textChanges.any((c) => c.from <= mid && mid < c.to);
    if (!gone) byOld[e.from] = e.ending!;
  }
  for (final e in b.endingChanges) {
    final m = e.from;
    var delta = 0;
    var inserted = false;
    for (var i = 0; i < a.textChanges.length; i++) {
      final c = a.textChanges[i];
      final newFrom = c.from + delta;
      if (newFrom > m) break;
      if (m < newFrom + c.insert.length) {
        aBreaks[i][countBreaks(c.insert, 0, m - newFrom)] = e.ending;
        inserted = true;
        break;
      }
      delta += c.insert.length - (c.to - c.from);
    }
    if (!inserted) byOld[m - delta] = e.ending!;
  }
  final offsets = byOld.keys.toList()..sort();
  return [for (final o in offsets) Change.ending(o, byOld[o]!)];
}

/// One ending a break of [c]'s insert, null for the dominant one.
List<LineEnding?> _breaksOf(Change c) => c.endings == null
    ? List.filled(countBreaks(c.insert), null)
    : List.of(c.endings!);

/// A set's sections over its input: a run of units kept ([retain]), or a
/// change deleting [del] units and inserting [ins].
final class _Sections {
  new(this._changes, this._length, this._breaks);

  final List<Change> _changes;
  final int _length;
  final List<List<LineEnding?>> _breaks;
  int _i = 0;
  int _pos = 0;

  bool done = false;
  bool replace = false;
  int retain = 0;
  int del = 0;
  String ins = '';
  int insAt = 0;
  int breakAt = 0;
  List<LineEnding?> ends = const [];

  /// Whether the current section has nothing left (and more may follow).
  bool get spent =>
      !done && (replace ? del == 0 && insAt == ins.length : retain == 0);

  /// Input units the current section consumes: kept or deleted.
  int get available => replace ? del : retain;

  void next() {
    if (_i < _changes.length) {
      final c = _changes[_i];
      if (c.from > _pos) {
        replace = false;
        retain = c.from - _pos;
        _pos = c.from;
        return;
      }
      replace = true;
      del = c.to - c.from;
      ins = c.insert;
      insAt = 0;
      breakAt = 0;
      ends = _breaks[_i];
      _pos = c.to;
      _i++;
      return;
    }
    replace = false;
    if (_pos < _length) {
      retain = _length - _pos;
      _pos = _length;
      return;
    }
    retain = 0;
    done = true;
  }
}

/// The composed set's text changes, merged where they touch.
final class _Builder {
  final _out = <Change>[];
  final _text = StringBuffer();
  final _ends = <LineEnding?>[];
  int _pos = 0;
  int _from = -1;
  int _to = 0;

  void retain(int n) {
    _close();
    _pos += n;
  }

  void delete(int n) {
    _open();
    _to += n;
    _pos += n;
  }

  void insert(String s, List<LineEnding?> ends) {
    if (s.isEmpty) return;
    _open();
    _text.write(s);
    _ends.addAll(ends);
  }

  List<Change> finish() {
    _close();
    return _out;
  }

  void _open() {
    if (_from >= 0) return;
    _from = _pos;
    _to = _pos;
  }

  void _close() {
    if (_from < 0) return;
    _emit(_from, _to, _text.toString(), _ends);
    _text.clear();
    _ends.clear();
    _from = -1;
  }

  /// One change, or several at one offset when its breaks mix explicit
  /// and dominant endings.
  void _emit(int from, int to, String text, List<LineEnding?> ends) {
    if (from == to && text.isEmpty) return;
    var start = 0;
    var piece = 0;
    var at = from;
    for (var i = 0, k = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) != 0x0A) continue;
      k++;
      if (k < ends.length && (ends[k] == null) != (ends[k - 1] == null)) {
        _out.add(_change(at, to, text.substring(start, i + 1), ends, piece, k));
        start = i + 1;
        piece = k;
        at = to;
      }
    }
    _out.add(_change(at, to, text.substring(start), ends, piece, ends.length));
  }

  static Change _change(
    int from,
    int to,
    String text,
    List<LineEnding?> ends,
    int first,
    int end,
  ) {
    if (first == end || ends[first] == null) return Change(from, to, text);
    return Change(
      from,
      to,
      text,
      endings: [for (var i = first; i < end; i++) ends[i]!],
    );
  }
}
