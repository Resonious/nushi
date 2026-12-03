import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/fold/kept_fold.dart';
import 'package:sumi/src/fold/reanchor.dart';
import 'package:sumi/src/fold/span_blocks.dart';
import 'package:sumi/src/text/document.dart';

/// [base] and [added] by header, an added span replacing a base one on the
/// same header.
List<Span<FoldMark>> mergedSpans(
  Iterable<Span<FoldMark>> base,
  List<Span<FoldMark>> added,
) {
  final byHeader = {
    for (final s in base) s.header: s,
    for (final s in added) s.header: s,
  };
  return byHeader.values.toList()..sort((a, b) => a.header.compareTo(b.header));
}

/// The lines whose hidden state may differ between fold spans [a] and
/// [b] of one document version, flat as `[first0, last0, …]`: the hidden
/// lines of every span in one and not the other. O(spans).
List<int> differingLines(SpanBlocks<FoldMark> a, SpanBlocks<FoldMark> b) {
  final out = <int>[];
  void add(Span<FoldMark> s) {
    if (s.last > s.header) out.addAll([s.header + 1, s.last]);
  }

  final x = a.spans.iterator;
  final y = b.spans.iterator;
  var hasX = x.moveNext();
  var hasY = y.moveNext();
  while (hasX || hasY) {
    if (hasX && hasY && x.current.header == y.current.header) {
      if (x.current.last != y.current.last) {
        add(x.current);
        add(y.current);
      }
      hasX = x.moveNext();
      hasY = y.moveNext();
    } else if (!hasY || (hasX && x.current.header < y.current.header)) {
      add(x.current);
      hasX = x.moveNext();
    } else {
      add(y.current);
      hasY = y.moveNext();
    }
  }
  return out;
}

/// [k] moved through [splices]: a line a splice replaced keeps its place
/// in the splice's new lines, clamped to them and to [lineCount].
KeptFold looseFold(KeptFold k, LineSplices splices, int lineCount) {
  var header = splices.mapLine(k.header);
  if (header < 0) {
    var delta = 0;
    for (final s in splices.list) {
      if (k.header < s.fromLine + s.oldCount) {
        final offset = k.header - s.fromLine;
        final inside = offset < s.newCount ? offset : s.newCount - 1;
        header = s.fromLine + delta + (inside < 0 ? 0 : inside);
        break;
      }
      delta += s.newCount - s.oldCount;
    }
  }
  if (header >= lineCount) header = lineCount - 1;
  if (header < 0) header = 0;
  return KeptFold(
    header,
    header + k.lastHidden - k.header,
    k.headHash,
    k.bodyHash,
  );
}

/// Whether [changes] (sorted) remove or replace units of line [line] of
/// [doc], its break included: a pure insertion at its start only pushes
/// it down (A.8.5).
bool replacesLine(List<Change> changes, CodeDocument doc, int line) =>
    changesMeet(changes, doc.lineStart(line) + 1, doc.lineEnd(line));

/// Whether any of [changes] (sorted) meets offsets [from]..[to].
bool changesMeet(List<Change> changes, int from, int to) {
  var lo = 0;
  var hi = changes.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (changes[mid].to < from) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo < changes.length && changes[lo].from <= to;
}
