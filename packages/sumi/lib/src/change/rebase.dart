import 'package:meta/meta.dart';
import 'package:sumi/src/change/change_set.dart';

/// [x] and [e], two sets on one document, each rebased over the other in
/// one walk: `(x.mapOver(e), e.mapOver(x))`, or null when a text change of
/// one intersects or touches a text change of the other.
///
/// History uses both halves: an entry rebased over a change from disk, and
/// the change carried back below that entry (A.7.3). An ending-only change
/// of one set is dropped when the other deletes its break, and kept
/// otherwise; where both set one break, each rebased set keeps its own.
@internal
(ChangeSet, ChangeSet)? rebasePair(ChangeSet x, ChangeSet e) {
  if (x.lengthBefore != e.lengthBefore) {
    throw ArgumentError.value(e, 'other', 'applies to another length');
  }
  final xs = x.textChanges;
  final es = e.textChanges;
  final xOut = <Change>[];
  final eOut = <Change>[];
  var i = 0;
  var j = 0;
  var xDelta = 0;
  var eDelta = 0;
  while (i < xs.length || j < es.length) {
    if (j == es.length || (i < xs.length && xs[i].to < es[j].from)) {
      final c = xs[i++];
      xOut.add(_shifted(c, eDelta));
      xDelta += c.insert.length - (c.to - c.from);
    } else if (i == xs.length || es[j].to < xs[i].from) {
      final c = es[j++];
      eOut.add(_shifted(c, xDelta));
      eDelta += c.insert.length - (c.to - c.from);
    } else {
      return null;
    }
  }
  final xAfter = e.lengthAfter + x.lengthAfter - x.lengthBefore;
  final eAfter = x.lengthAfter + e.lengthAfter - e.lengthBefore;
  return (
    ChangeSet.trusted(
      xOut,
      _endingsOver(x.endingChanges, es),
      e.lengthAfter,
      xAfter,
    ),
    ChangeSet.trusted(
      eOut,
      _endingsOver(e.endingChanges, xs),
      x.lengthAfter,
      eAfter,
    ),
  );
}

/// Whether a text change of [a] intersects or touches one of [b]'s.
@internal
bool setsTouch(ChangeSet a, ChangeSet b) {
  final left = a.textChanges;
  final right = b.textChanges;
  var i = 0;
  var j = 0;
  while (i < left.length && j < right.length) {
    if (left[i].to < right[j].from) {
      i++;
    } else if (right[j].to < left[i].from) {
      j++;
    } else {
      return true;
    }
  }
  return false;
}

Change _shifted(Change c, int delta) => delta == 0
    ? c
    : Change(c.from + delta, c.to + delta, c.insert, endings: c.endings);

/// [endings] moved past [over]'s text changes; one whose break [over]
/// deletes is dropped.
List<Change> _endingsOver(List<Change> endings, List<Change> over) {
  if (endings.isEmpty) return const [];
  final out = <Change>[];
  var k = 0;
  var delta = 0;
  for (final e in endings) {
    final b = e.from;
    for (; k < over.length && over[k].to <= b; k++) {
      delta += over[k].insert.length - (over[k].to - over[k].from);
    }
    if (k < over.length && over[k].from <= b) continue;
    out.add(delta == 0 ? e : Change.ending(b + delta, e.ending!));
  }
  return out;
}
