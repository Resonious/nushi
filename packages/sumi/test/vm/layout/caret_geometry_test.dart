import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../../support/widget/surface.dart';
import '../support/fonts.dart';

void main() {
  group('B-SEL', () {
    // B-SEL-2: caret x comes from layout, not from cells.
    testWidgets('from layout', (t) async {
      final fonts = (await t.runAsync(loadTestFonts))!;
      final theme = testTheme(
        text: testText.copyWith(fontFamilyFallback: fonts.fallback),
      );
      const line = '日本語 mixed かな text 漢字';
      final c = testController(line);
      await pumpCode(t, c, theme: theme, wrap: false);
      final box = codeBox(t);
      final layout = box.rowsInView.pieces.single.layout;
      final afterKanji = layout.caretRect(3, CaretBias.downstream).left;
      expect(afterKanji, closeTo(3 * box.metrics!.wideAdvance, 0.01));
      expect(afterKanji, isNot(6 * box.metrics!.narrowAdvance));
      var last = -1.0;
      for (var i = 0; i <= line.length; i++) {
        final x = layout.caretRect(i, CaretBias.downstream).left;
        expect(x, greaterThan(last), reason: 'offset $i');
        last = x;
      }
    });
  }, skip: 'lane (a)');
}
