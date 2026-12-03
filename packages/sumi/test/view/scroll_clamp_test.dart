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
  });
}
