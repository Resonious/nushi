import 'package:diff_view/diff_view.dart';
import 'package:find/find.dart' show Query;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/diff_find.dart';
import 'package:nushi/editor/syntax.dart';
import 'package:nushi/theme/tokens.dart' show Capture;

import 'big_sql.dart';

// ⌘F in a large diff (1 MiB a side, the most Changes shows): a line is
// drawn with its matches only once the view asks for it, and a step draws
// again only the lines whose current match it moved.

void main() {
  test("a large diff's lines are drawn with their matches as they're "
      'asked for; a step draws only the two it moved between', () {
    final old = bigSql(1000 << 10);
    final neu = old.replaceAll('released early', 'released late');
    final diff = TextDiff.compute(old, neu, path: 'dump.sql');
    final doc = diff.document;
    final lines = SyntaxLines(diff.lines, doc.oldLineCount, doc.newLineCount);
    final hits = findInDiff(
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
      "first one's marks while it looks", () {
    final old = bigSql(1000 << 10, rows: 1);
    final neu = old.replaceAll('released early', 'released late');
    final diff = TextDiff.compute(old, neu, path: 'dump.sql');
    final doc = diff.document;
    final lines = SyntaxLines(diff.lines, doc.oldLineCount, doc.newLineCount);
    final se = findInDiff(
      lines.plainAt,
      doc.oldLineCount,
      doc.newLineCount,
      'se',
    );
    lines.mark(Query('se'), se.steps.first);
    SyntaxLines.linesMarked = 0;
    final sel = findInDiff(
      lines.plainAt,
      doc.oldLineCount,
      doc.newLineCount,
      'sel',
    );
    expect(sel.steps, isNotEmpty);
    expect(SyntaxLines.linesMarked, 0);
  });

  test("each line draws the same marks as the whole find's hits did: "
      'overlapping and case variants, both sides, an unchanged line too', () {
    const old = 'Aaaa keep\nGone aAa\nsame AA line\nend\n';
    const neu = 'aAAa keep\nnew AAA here\nsame AA line\nend\n';
    final diff = TextDiff.compute(old, neu, path: 'f.txt');
    final doc = diff.document;
    final lines = SyntaxLines(diff.lines, doc.oldLineCount, doc.newLineCount);
    final hits = findInDiff(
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
}
