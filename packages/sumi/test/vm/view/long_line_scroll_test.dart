import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/surface.dart';

void main() {
  group('B-LONG', () {
    // B-LONG-4: sideways in an unwrapped 2 MB line of CJK and ASCII, a
    // chunk left of the anchor measured off its estimate moves nothing
    // on screen, corrected in the same layout pass.
    testWidgets('sideways anchor holds', (t) async {
      final b = StringBuffer();
      var i = 0;
      while (b.length < 2000000) {
        b.write(i.isEven ? 'let v$i = "語句$i"; ' : '漢字かな$i, ');
        i++;
      }
      final c = testController(b.toString().substring(0, 2000000));
      await pumpCode(t, c, wrap: false);
      final h = horizontalOf(t);
      h.jumpTo(h.maxScrollExtent / 2);
      await t.pump();
      final box = codeBox(t);
      final g = box.geometry!;
      // The chunk under the left edge and its first glyph's screen x.
      final anchor = box.rowsInView.pieces.firstWhere(
        (p) => g.textLeft + p.left + p.layout.widthPx > g.textArea.left,
      );
      final x = g.textLeft + anchor.left;
      // Scroll left so a chunk before it is laid out and measured.
      CodeTextStats.layoutCycles = 0;
      h.jumpTo(h.pixels - 3000);
      await t.pump();
      h.jumpTo(h.pixels + 3000);
      CodeTextStats.layoutCycles = 0;
      await t.pump();
      expect(CodeTextStats.layoutCycles, lessThanOrEqualTo(2));
      final after = codeBox(t).rowsInView.pieces
          .firstWhere((p) => p.chunk == anchor.chunk);
      expect(codeBox(t).geometry!.textLeft + after.left, x);
    });

    // B.2.6: the same hold when a chunk left of the anchor takes a width
    // its estimate did not (as a real font's fallback run can).
    testWidgets('a wider chunk to the left moves nothing', (t) async {
      final c = testController(oneLine(200000));
      await pumpCode(t, c, wrap: false);
      final h = horizontalOf(t);
      h.jumpTo(h.maxScrollExtent / 2);
      await t.pump();
      final g = codeBox(t).geometry!;
      final anchor = codeBox(t).rowsInView.pieces.firstWhere(
        (p) => g.textLeft + p.left + p.layout.widthPx > g.textArea.left,
      );
      expect(anchor.chunk, greaterThan(0));
      final x = g.textLeft + anchor.left;
      final pixels = h.pixels;
      final long = modelOf(c).rows.longLine(0)!;
      long.setMeasured(0, 1, widthPx: long.chunkWidth(0) + 100);
      CodeTextStats.layoutCycles = 0;
      codeBox(t).markNeedsLayout();
      await t.pump();
      expect(CodeTextStats.layoutCycles, lessThanOrEqualTo(2));
      expect(h.pixels, pixels + 100);
      final after = codeBox(t).rowsInView.pieces
          .firstWhere((p) => p.chunk == anchor.chunk);
      expect(codeBox(t).geometry!.textLeft + after.left, x);
    });

    // B.2.6: a frame on a long line reads the index O(log chunks): one
    // sideways step unwrapped and one screen down wrapped read the same
    // at 500,000 units and at 5 MiB, but for the log term.
    testWidgets('work a frame does not grow with the line', (t) async {
      Future<({int side, int down})> readsAt(int units) async {
        final c = testController(oneLine(units));
        await pumpCode(t, c, wrap: false);
        final h = horizontalOf(t);
        h.jumpTo(h.maxScrollExtent / 2);
        await t.pump();
        CoreStats.indexReads = 0;
        h.jumpTo(h.pixels + 50);
        await t.pump();
        final side = CoreStats.indexReads;
        await pumpCode(t, c);
        final v = verticalOf(t);
        v.jumpTo((v.maxScrollExtent / 2).roundToDouble());
        await t.pump();
        CoreStats.indexReads = 0;
        v.jumpTo(v.pixels + 17.0 * surfaceRows);
        await t.pump();
        final down = CoreStats.indexReads;
        await t.pumpWidget(const SizedBox());
        return (side: side, down: down);
      }

      final small = await readsAt(500000);
      final large = await readsAt(5 << 20);
      // The log term: about 4 more tree levels, a few dozen lookups.
      expect(large.side - small.side, lessThanOrEqualTo(4 * 32));
      expect(large.down - small.down, lessThanOrEqualTo(4 * 32));
    });
  });
}
