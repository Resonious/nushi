import 'package:diff_view/diff_view.dart';
import 'package:find/find.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/diff_find.dart';
import 'package:nushi/editor/syntax.dart';
import 'package:nushi/theme/tokens.dart' show Capture;

import 'big_sql.dart';

// ⌘F in a large diff (1 MiB a side, the most Changes shows): its lines
// are searched between frames, through `DiffHaystack`, and find what the
// whole walk it replaced found, in the same order; a line is drawn with
// its matches only once the view asks for it, and a step draws again only
// the lines whose current match it moved.

/// What ⌘F found in a diff before it was searched a slice at a time, kept
/// as the reference: `steps`, the hits ⏎ goes through, top to bottom; and
/// `also`, the same text on an unchanged line's other side, marked but not
/// counted.
({List<DiffHit> steps, List<DiffHit> also}) _wholeFind(
  DiffLine? Function(PaneSide side, int line) lineAt,
  int oldLines,
  int newLines,
  String query,
) {
  final q = Query(query);
  final steps = <DiffHit>[];
  final also = <DiffHit>[];
  void add(List<DiffHit> to, PaneSide side, DiffLine l) {
    for (final (start, end) in q.hitsIn(l.text)) {
      to.add((side: side, line: l.line, start: start, length: end - start));
    }
  }

  var (o, n) = (0, 0);
  while (o < oldLines || n < newLines) {
    final old = o < oldLines ? lineAt(PaneSide.old, o) : null;
    final neu = n < newLines ? lineAt(PaneSide.neu, n) : null;
    if (old != null && old.kind != LineKind.unchanged) {
      add(steps, PaneSide.old, old);
      o++;
    } else if (neu != null && neu.kind != LineKind.unchanged) {
      add(steps, PaneSide.neu, neu);
      n++;
    } else {
      if (neu != null) add(steps, PaneSide.neu, neu);
      if (old != null) add(also, PaneSide.old, old);
      o++;
      n++;
    }
  }
  return (steps: steps, also: also);
}

/// A search of [haystack] for [query] run to its end, its slices on the
/// event loop: what it found, as hits.
Future<({List<DiffHit> hits, bool more, int earlier})> _searched(
  DiffHaystack haystack,
  String query, {
  int ceiling = findCeiling,
  SearchOrder order = SearchOrder.forward,
}) async {
  Found? found;
  Search().start(
    haystack,
    Query(query),
    ceiling: ceiling,
    order: order,
    done: (f) => found = f,
  );
  while (found == null) {
    await Future<void>.delayed(Duration.zero);
  }
  final f = found!;
  return (
    hits: [
      for (var i = 0; i < f.hits.length; i++)
        haystack.hit(f.hits.segment(i), f.hits.start(i), f.hits.end(i)),
    ],
    more: f.more,
    earlier: f.earlier,
  );
}

void main() {
  test("a large diff's lines are drawn with their matches as they're "
      'asked for; a step draws only the two it moved between', () {
    final old = bigSql(1000 << 10);
    final neu = old.replaceAll('released early', 'released late');
    final diff = TextDiff.compute(old, neu, path: 'dump.sql');
    final doc = diff.document;
    final lines = SyntaxLines(diff.lines, doc.oldLineCount, doc.newLineCount);
    final hits = _wholeFind(
      lines.plainAt,
      doc.oldLineCount,
      doc.newLineCount,
      's',
    );
    final all = [...hits.steps, ...hits.also];
    expect(hits.steps.length, greaterThan(10000));
    // In sight: the new side's first 40 lines.
    void look() {
      for (var i = 0; i < 40; i++) {
        lines.lineAt(PaneSide.neu, i);
      }
    }

    SyntaxLines.linesMarked = 0;
    lines.mark(Query('s'), hits.steps.first);
    look();
    expect(SyntaxLines.linesMarked, lessThanOrEqualTo(40));
    SyntaxLines.linesMarked = 0;
    lines.mark(Query('s'), hits.steps[1]);
    look();
    expect(SyntaxLines.linesMarked, lessThanOrEqualTo(2));
    // Drawn as before: each of a line's matches a changed word, the
    // current one in its own capture.
    final first = hits.steps.first;
    final drawn = lines.lineAt(first.side, first.line)!;
    final plain = diff.lines.lineAt(first.side, first.line)!;
    final on = [
      for (final h in all)
        if (h.side == first.side && h.line == first.line) h,
    ];
    expect(drawn.inner.length, plain.inner.length + on.length * 3);
    expect(drawn.text, plain.text);
  });

  test('a second query reads the lines plain: none is drawn with the '
      "first one's marks while it looks", () async {
    final old = bigSql(1000 << 10, rows: 1);
    final neu = old.replaceAll('released early', 'released late');
    final diff = TextDiff.compute(old, neu, path: 'dump.sql');
    final doc = diff.document;
    final lines = SyntaxLines(diff.lines, doc.oldLineCount, doc.newLineCount);
    final se = _wholeFind(
      lines.plainAt,
      doc.oldLineCount,
      doc.newLineCount,
      'se',
    );
    lines.mark(Query('se'), se.steps.first);
    SyntaxLines.linesMarked = 0;
    final sel = await _searched(
      DiffHaystack(lines.plainAt, doc.oldLineCount, doc.newLineCount),
      'sel',
    );
    expect(sel.hits, isNotEmpty);
    expect(SyntaxLines.linesMarked, 0);
  });

  test("each line draws the same marks as the whole find's hits did: "
      'overlapping and case variants, both sides, an unchanged line too', () {
    const old = 'Aaaa keep\nGone aAa\nsame AA line\nend\n';
    const neu = 'aAAa keep\nnew AAA here\nsame AA line\nend\n';
    final diff = TextDiff.compute(old, neu, path: 'f.txt');
    final doc = diff.document;
    final lines = SyntaxLines(diff.lines, doc.oldLineCount, doc.newLineCount);
    final hits = _wholeFind(
      lines.plainAt,
      doc.oldLineCount,
      doc.newLineCount,
      'aa',
    );
    final all = [...hits.steps, ...hits.also];
    expect(hits.also, isNotEmpty, reason: 'an unchanged line is found');
    final now = hits.steps[1];
    lines.mark(Query('aa'), now);
    for (final (side, count) in [
      (PaneSide.old, doc.oldLineCount),
      (PaneSide.neu, doc.newLineCount),
    ]) {
      for (var i = 0; i < count; i++) {
        final plain = lines.plainAt(side, i)!;
        final on = [
          for (final h in all)
            if (h.side == side && h.line == i) h,
        ];
        final want = on.isEmpty
            ? plain
            : markHits(
                plain,
                on,
                now,
                mark: Capture.values.length,
                markNow: Capture.values.length + 1,
              );
        final drawn = lines.lineAt(side, i)!;
        expect(drawn.syntax, want.syntax, reason: '$side $i');
        expect(drawn.inner, want.inner, reason: '$side $i');
      }
    }
  });

  test(
    'the sliced search finds what the whole walk found, in its order: '
    'overlapping and case variants, both sides, an unchanged line once',
    () async {
      const old = 'Aaaa keep\nGone aAa\nsame AA line\nAAAAA\nend\n';
      const neu = 'aAAa keep\nnew AAA here\nsame AA line\naaa\nend\nAa\n';
      final diff = TextDiff.compute(old, neu, path: 'f.txt');
      final doc = diff.document;
      final haystack = DiffHaystack(
        diff.lines.lineAt,
        doc.oldLineCount,
        doc.newLineCount,
      );
      for (final q in ['aa', 'AA', 'aAa', 'a', 'same aa', 'zz']) {
        final want = _wholeFind(
          diff.lines.lineAt,
          doc.oldLineCount,
          doc.newLineCount,
          q,
        ).steps;
        final got = await _searched(haystack, q);
        expect(got.hits, want, reason: q);
        expect(got.more, isFalse, reason: q);
      }
      // Overlapping text is found as the walk found it: one after another.
      expect(
        [
          for (final h in (await _searched(haystack, 'aa')).hits)
            if (h.side == PaneSide.old && h.line == 3) h.start,
        ],
        [0, 2],
      );
    },
  );

  test(
    "a large diff's search keeps the walk's first 10,000 hits and says "
    'there are more; from the end, its last 10,000 and how many before',
    () async {
      final old = bigSql(1000 << 10);
      final neu = old.replaceAll('released early', 'Released Late');
      final diff = TextDiff.compute(old, neu, path: 'dump.sql');
      final doc = diff.document;
      final haystack = DiffHaystack(
        diff.lines.lineAt,
        doc.oldLineCount,
        doc.newLineCount,
      );
      for (final q in ['s', 'RE', 'released l']) {
        final want = _wholeFind(
          diff.lines.lineAt,
          doc.oldLineCount,
          doc.newLineCount,
          q,
        ).steps;
        expect(want, isNotEmpty, reason: q);
        final top = await _searched(haystack, q);
        expect(top.hits, want.take(findCeiling).toList(), reason: q);
        expect(top.more, want.length > findCeiling, reason: q);
        final end = await _searched(haystack, q, order: SearchOrder.backward);
        final before = (want.length - findCeiling).clamp(0, want.length);
        expect(end.hits, want.skip(before).toList(), reason: q);
        expect(end.earlier, before, reason: q);
        final all = await _searched(haystack, q, ceiling: 1 << 30);
        expect(all.hits, want, reason: q);
      }
    },
  );
}
