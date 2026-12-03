import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/layout/code_metrics.dart';
import 'package:sumi/sumi.dart';

import '../../support/widget/surface.dart';
import '../support/fonts.dart';

double _width(String text, TextStyle style) {
  final p = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  final w = p.width;
  p.dispose();
  return w;
}

void main() {
  group('B-STRUT', () {
    // B-STRUT-2, K20's text size half.
    testWidgets('advances measured once', (t) async {
      final fonts = (await t.runAsync(loadTestFonts))!;
      final theme = testTheme(
        text: testText.copyWith(fontFamilyFallback: fonts.fallback),
      );
      final c = testController('alpha\nbeta\n漢字\n');
      await pumpCode(t, c, theme: theme);
      expect(CodeTextStats.wideFactorMeasured, 1);
      CodeMetrics.measure(theme, TextScaler.noScaling);
      await pumpCode(
        t,
        c,
        theme: testTheme(
          text: testText.copyWith(fontFamilyFallback: fonts.fallback),
        ),
      );
      expect(CodeTextStats.wideFactorMeasured, 1, reason: 'same font, size');
      await pumpCode(
        t,
        c,
        theme: theme,
        textScaler: const TextScaler.linear(1.5),
      );
      expect(CodeTextStats.wideFactorMeasured, 2, reason: 'a new scaler');
    });

    // B-STRUT-3.
    testWidgets('wide advance is measured', (t) async {
      final fonts = (await t.runAsync(loadTestFonts))!;
      final style = testText.copyWith(fontFamilyFallback: fonts.fallback);
      final m = CodeMetrics.measure(
        testTheme(text: style),
        TextScaler.noScaling,
      );
      // Widths of a style without the row height, as measured once.
      final bare = TextStyle(
        fontFamily: testFamily,
        fontFamilyFallback: fonts.fallback,
        fontSize: 12,
      );
      expect(_width('あ', bare), m.wideAdvance);
      expect(m.narrowAdvance, _width('0', bare));
      // No grid snapping: a kanji is about 1.667 cells (F14), not 2.
      expect(m.wideAdvance, isNot(2 * m.narrowAdvance));
    });
  }, skip: 'lane (a)');
}
