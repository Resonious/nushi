import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/rows.dart';
import '../../support/widget/surface.dart';

void main() {
  group('B-WRAP', () {
    // B-WRAP-2, K20: a resize re-estimates every line once, shapes only
    // the rows in view and keeps the anchor's row on screen exactly.
    testWidgets('resize', (t) async {
      const n = 300000;
      final c = testController(codeLines(n));
      await pumpCode(t, c);
      final box = codeBox(t);
      final narrow = box.metrics!.narrowAdvance;
      double widthFor(int columns) =>
          codeBox(t).geometry!.gutter.right + columns * narrow;
      await pumpCode(t, c, size: Size(widthFor(100), testSurface.height));
      verticalOf(t).jumpTo(verticalOf(t).maxScrollExtent / 2);
      await t.pump();
      final top = c.place.topLine;
      final y = rowY(t, top);
      CodeTextStats.reset();
      CodeText.debugDeterministicCaret = true;
      await pumpCode(t, c, size: Size(widthFor(40), testSurface.height));
      expect(CoreStats.rowsEstimated, n);
      expect(CodeTextStats.linesShaped, lessThanOrEqualTo(surfaceBudget));
      expect(rowY(t, top), y);

      // A text size change measures the advances once more.
      CodeTextStats.reset();
      CodeText.debugDeterministicCaret = true;
      await pumpCode(
        t,
        c,
        size: Size(widthFor(40), testSurface.height),
        textScaler: const TextScaler.linear(1.25),
      );
      expect(CodeTextStats.wideFactorMeasured, 1);
      expect(CoreStats.rowsEstimated, n);
      expect(CodeTextStats.linesShaped, lessThanOrEqualTo(surfaceBudget));
    });

    // B.2.4: unwrapped, a width changes no line's rows or width, so a
    // resize re-estimates nothing (a window drag pays it every frame).
    testWidgets('unwrapped resize estimates nothing', (t) async {
      const n = 300000;
      final c = testController(codeLines(n));
      await pumpCode(t, c, wrap: false);
      CodeTextStats.reset();
      CodeText.debugDeterministicCaret = true;
      await pumpCode(
        t,
        c,
        wrap: false,
        size: Size(testSurface.width - 10, testSurface.height),
      );
      expect(CoreStats.rowsEstimated, 0);
      expect(CoreStats.indexWrites, lessThan(1000));
    });
  });
}
