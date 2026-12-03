import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/surface.dart';

void main() {
  group('B-SCROLL', () {
    // B-SCROLL-6: no path asks for a negative offset: a find reveal with
    // scroll past end, a centring jump on a short file, a host's offset.
    testWidgets('never negative', (t) async {
      final c = testController(codeLines(30));
      await pumpCode(t, c, scrollPastEnd: true);
      final v = verticalOf(t);
      c.reveal(const CodeRange(0, 4), at: 0.5, select: true);
      await t.pump();
      expect(v.pixels, greaterThanOrEqualTo(0));
      c.goTo(1);
      await t.pump();
      expect(v.pixels, greaterThanOrEqualTo(0));
      v.jumpTo(-40);
      await t.pump();
      expect(v.pixels, greaterThanOrEqualTo(0));
      expect(codeBox(t).rowsInView.firstLine, 0);
      expect(t.takeException(), isNull);
      await pumpCode(t, c, padding: const EdgeInsets.only(top: 60));
      c.reveal(CodeRange(0, c.document.lineEnd(0)), select: true);
      await t.pump();
      expect(v.pixels, 0);
      expect(codeBox(t).rowsInView.firstLine, 0);
    });

    // B.5.1's extent with scroll past end: scrolled to the end, the last
    // row's top is at padding.top, whatever the bottom padding; off, its
    // foot sits on padding.bottom.
    testWidgets('past end brings the last row to the top inset', (t) async {
      const pad = EdgeInsets.fromLTRB(0, 22, 0, 28);
      final c = testController(codeLines(200));
      final last = c.document.lineCount - 1;
      for (final on in [true, false]) {
        await pumpCode(t, c, scrollPastEnd: on, padding: pad);
        final v = verticalOf(t)..jumpTo(1e9);
        await t.pump();
        v.jumpTo(v.maxScrollExtent);
        await t.pump();
        final row = c.globalRectOfLines(last, last)!;
        final box = t.getRect(find.byType(CodeText));
        if (on) {
          expect(row.top - box.top, pad.top);
        } else {
          expect(box.bottom - row.bottom, pad.bottom);
        }
      }
    });

    // B.5.1: an offset past the extent (here a shorter text swapped in)
    // is clamped before the anchor is taken, so the frame lands in two
    // layout cycles even when the lines above the end measure a row more
    // than their estimate.
    testWidgets('a shorter text lands in two cycles', (t) async {
      String wrapping(int n) => [
        for (var i = 0; i < n; i++)
          [for (var j = 0; j < 7; j++) ('part$j$i' * 4).substring(0, 20)]
              .join(' '),
      ].join('\n');
      final long = testController(wrapping(20000));
      await pumpCode(t, long);
      final v = verticalOf(t);
      v.jumpTo(v.maxScrollExtent / 2);
      await t.pump();
      final short = testController(wrapping(600));
      CodeTextStats.layoutCycles = 0;
      await pumpCode(t, short);
      expect(t.takeException(), isNull);
      expect(CodeTextStats.layoutCycles, lessThanOrEqualTo(2));
      expect(v.pixels, lessThanOrEqualTo(v.maxScrollExtent));
    });
  });
}
