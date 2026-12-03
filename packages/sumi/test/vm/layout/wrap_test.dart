import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/widget/surface.dart';
import '../support/fonts.dart';

void main() {
  group('B-WRAP', () {
    // B-WRAP-1: ICU's basic kinsoku through the paragraph's own breaker.
    testWidgets('basic kinsoku', (t) async {
      final fonts = (await t.runAsync(loadTestFonts))!;
      final theme = testTheme(
        text: testText.copyWith(fontFamilyFallback: fonts.fallback),
      );
      const line = '東京の朝は「静かな」時間です。読みます、書きます。「はい」';
      final c = testController(line);
      await pumpCode(t, c, theme: theme);
      final box = codeBox(t);
      final g = box.geometry!;
      // A text area four wide glyphs wide.
      final width = g.gutter.right + 4 * box.metrics!.wideAdvance + 0.5;
      await pumpCode(t, c, theme: theme, size: Size(width, 400));
      final layout = codeBox(t).rowsInView.pieces.single.layout;
      expect(layout.rows, greaterThan(4));
      final lh = codeBox(t).metrics!.lineHeight;
      for (var row = 0; row < layout.rows; row++) {
        final start = layout.offsetAt(Offset(0, row * lh + 1)).column;
        final end = layout.offsetAt(Offset(1e6, row * lh + 1)).column;
        expect('。、」'.contains(line[start]), isFalse, reason: 'row $row');
        expect(line[end - 1], isNot('「'), reason: 'row $row');
      }
    });
  }, skip: 'lane (a)');
}
