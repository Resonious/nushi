import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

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
  }, skip: 'lane (b)');
}
