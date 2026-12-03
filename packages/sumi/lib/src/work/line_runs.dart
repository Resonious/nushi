import 'package:sumi/src/change/splices.dart';

/// Sorted, disjoint runs of lines `[from, to)`, flattened as
/// `from0, to0, from1, to1, …`: the lines a job still has to do.
typedef LineRuns = List<int>;

/// [runs] through [splices]: lines inside a splice are dropped, the rest
/// shifted.
LineRuns mapRuns(LineRuns runs, LineSplices splices) {
  if (splices.list.isEmpty) return runs;
  final out = <int>[];
  for (var i = 0; i < runs.length; i += 2) {
    var from = runs[i];
    final to = runs[i + 1];
    for (final s in splices.list) {
      final end = s.fromLine + s.oldCount;
      if (end <= from) continue;
      if (s.fromLine >= to) break;
      if (s.fromLine > from) _add(out, splices, from, s.fromLine);
      from = end;
      if (from >= to) break;
    }
    if (from < to) _add(out, splices, from, to);
  }
  return out;
}

/// Adds `[start, end)` to [runs], merging with the last run where they
/// touch; [runs] stays sorted when added in order.
LineRuns addRun(LineRuns runs, int start, int end) {
  if (start >= end) return runs;
  var from = start;
  var to = end;
  final out = <int>[];
  var placed = false;
  for (var i = 0; i < runs.length; i += 2) {
    final a = runs[i];
    final b = runs[i + 1];
    if (b < from) {
      out.addAll([a, b]);
    } else if (a > to) {
      if (!placed) out.addAll([from, to]);
      placed = true;
      out.addAll([a, b]);
    } else {
      from = a < from ? a : from;
      to = b > to ? b : to;
    }
  }
  if (!placed) out.addAll([from, to]);
  return out;
}

/// [runs] without `[from, to)`.
LineRuns removeRun(LineRuns runs, int from, int to) {
  final out = <int>[];
  for (var i = 0; i < runs.length; i += 2) {
    final a = runs[i];
    final b = runs[i + 1];
    if (b <= from || a >= to) {
      out.addAll([a, b]);
      continue;
    }
    if (a < from) out.addAll([a, from]);
    if (b > to) out.addAll([to, b]);
  }
  return out;
}

void _add(List<int> out, LineSplices splices, int from, int to) {
  final a = splices.mapLine(from);
  if (out.isNotEmpty && out.last == a) {
    out.last = a + to - from;
  } else {
    out.addAll([a, a + to - from]);
  }
}
