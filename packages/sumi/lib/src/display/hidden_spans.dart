import 'package:sumi/src/change/splices.dart';

/// Hidden lines as sorted, disjoint inclusive ranges, flat as
/// `[first0, last0, first1, last1, …]`: what the row index last hid, kept
/// in step with its lines so a fold change rewrites only the lines whose
/// visibility differs (A.9).
typedef HiddenSpans = List<int>;

/// The lines folds hide: `header + 1 .. lastHidden` of each outermost
/// span.
HiddenSpans hiddenOf(Iterable<({int header, int lastHidden})> outermost) => [
  for (final s in outermost)
    if (s.lastHidden > s.header) ...[s.header + 1, s.lastHidden],
];

/// [spans] through [splices]: lines a splice replaced leave (the index
/// writes new lines shown), the rest shift. O(spans + splices).
HiddenSpans mapHidden(HiddenSpans spans, LineSplices splices) {
  final list = splices.list;
  if (spans.isEmpty || list.isEmpty) return spans;
  final out = <int>[];
  var next = 0;
  var delta = 0;
  void emit(int first, int last) {
    if (out.isNotEmpty && out.last == first + delta - 1) {
      out.last = last + delta;
    } else {
      out
        ..add(first + delta)
        ..add(last + delta);
    }
  }

  for (var i = 0; i < spans.length; i += 2) {
    var at = spans[i];
    final last = spans[i + 1];
    while (at <= last) {
      while (next < list.length &&
          list[next].fromLine + list[next].oldCount <= at) {
        delta += list[next].newCount - list[next].oldCount;
        next++;
      }
      if (next == list.length || list[next].fromLine > last) {
        emit(at, last);
        break;
      }
      final s = list[next];
      if (s.fromLine > at) emit(at, s.fromLine - 1);
      at = s.fromLine + s.oldCount;
    }
  }
  return out;
}

/// Calls [each] with every range of lines in [a] and not in [b], in order.
void eachOnlyIn(HiddenSpans a, HiddenSpans b, void Function(int, int) each) {
  var j = 0;
  for (var i = 0; i < a.length; i += 2) {
    var at = a[i];
    final last = a[i + 1];
    while (j < b.length && b[j + 1] < at) {
      j += 2;
    }
    var k = j;
    while (at <= last) {
      if (k == b.length || b[k] > last) {
        each(at, last);
        break;
      }
      if (b[k] > at) each(at, b[k] - 1);
      at = b[k + 1] + 1;
      k += 2;
    }
  }
}
