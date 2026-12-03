import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/src/fold/span_blocks.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// Nested or disjoint spans over [lines] lines, about [n] of them.
List<Span<int>> _spans(Random r, int n, int lines) {
  final raw = <Span<int>>[];
  for (var i = 0; i < n; i++) {
    final h = r.nextInt(lines - 1);
    final reach = r.nextInt(8) == 0 ? 200 : 6;
    final last = min(lines - 1, h + 1 + r.nextInt(reach));
    raw.add((header: h, last: last, data: i));
  }
  raw.sort((a, b) => a.header.compareTo(b.header));
  return nestedOnly(raw);
}

/// The naive [SpanBlocks.map]: the same rule on a plain list.
List<Span<int>> _naiveMap(
  List<Span<int>> spans,
  LineSplices splices,
  int reach,
  SpanDecide<int> decide,
) {
  final touched = <int>{};
  for (final s in splices.list) {
    final from = s.fromLine - reach;
    final end = s.fromLine + s.oldCount;
    for (var i = 0; i < spans.length; i++) {
      final x = spans[i];
      if ((x.header <= from && from <= x.last) ||
          (x.header > from && x.header < end)) {
        touched.add(i);
      }
    }
  }
  int shift(int h) {
    var d = 0;
    for (final s in splices.list) {
      if (s.fromLine + s.oldCount <= h) d += s.newCount - s.oldCount;
    }
    return d;
  }

  final byHeader = <int, Span<int>>{};
  final decided = <Span<int>>[];
  for (var i = 0; i < spans.length; i++) {
    final x = spans[i];
    if (touched.contains(i)) {
      final next = decide(x.header, x.last, x.data);
      if (next != null) decided.add(next);
    } else {
      final d = shift(x.header);
      byHeader[x.header + d] = (
        header: x.header + d,
        last: x.last + d,
        data: x.data,
      );
    }
  }
  var placed = -0x40000000;
  for (final d in decided) {
    if (d.header <= placed) continue;
    placed = d.header;
    byHeader[d.header] = d;
  }
  return byHeader.values.toList()..sort((a, b) => a.header.compareTo(b.header));
}

void main() {
  setUp(CoreStats.reset);

  test('the span tree equals a plain list', () {
    final r = Random(3);
    for (var round = 0; round < 6; round++) {
      // Rounds 0 and 1 hold more than 64 × 32 spans: three levels.
      var lines = round < 2 ? 60000 : 30000;
      var list = _spans(r, round < 2 ? 9000 : 200 + r.nextInt(3000), lines);
      if (round < 2) expect(list.length, greaterThan(64 * 32));
      var blocks = SpanBlocks<int>.fromSorted(list);
      for (var op = 0; op < 150; op++) {
        final what = 'round $round op $op';
        switch (r.nextInt(4)) {
          case 0:
            final h = r.nextInt(lines - 2);
            final span = (header: h, last: h + 1, data: -op);
            blocks = blocks.withSpan(span);
            list = [...list.where((s) => s.header != h), span]
              ..sort((a, b) => a.header.compareTo(b.header));
          case 1:
            if (list.isEmpty) continue;
            final gone = <int>{
              for (var k = 0; k < 1 + r.nextInt(40); k++)
                list[r.nextInt(list.length)].header,
            };
            blocks = blocks.without(gone.toList()..sort());
            list = [...list.where((s) => !gone.contains(s.header))];
          default:
            final splices = <LineSplice>[];
            var at = r.nextInt(lines ~/ 2);
            while (at < lines && splices.length < 3) {
              final old = 1 + r.nextInt(r.nextBool() ? 3 : 400);
              if (at + old > lines) break;
              splices.add(
                LineSplice(at, old, r.nextInt(r.nextBool() ? 4 : 600)),
              );
              at += old + 1 + r.nextInt(5000);
            }
            final set = LineSplices(splices);
            final reach = r.nextInt(2);
            Span<int>? decide(int h, int l, int data) =>
                (h + data).isEven ? null : (header: h, last: l, data: data);
            blocks = blocks.map(set, reach: reach, decide: decide);
            list = _naiveMap(list, set, reach, decide);
            lines += set.delta;
        }
        expect(blocks.spans.toList(), list, reason: what);
        expect(blocks.length, list.length, reason: what);
        for (var k = 0; k < 20 && list.isNotEmpty; k++) {
          final i = r.nextInt(list.length);
          expect(blocks.at(i), list[i], reason: what);
          expect(blocks.spansFrom(i).first, list[i], reason: what);
          expect(blocks.indexOfHeader(list[i].header), i, reason: what);
          final line = r.nextInt(lines);
          final hidden = r.nextBool();
          final want = [
            for (var j = list.length - 1; j >= 0; j--)
              if ((hidden ? list[j].header < line : list[j].header <= line) &&
                  line <= list[j].last)
                (index: j, span: list[j]),
          ];
          expect(blocks.holding(line, hidden: hidden), want, reason: what);
          expect(
            blocks.lastAtOrBefore(line),
            list.lastIndexWhere((s) => s.header <= line),
            reason: what,
          );
        }
      }
    }
  });
}
