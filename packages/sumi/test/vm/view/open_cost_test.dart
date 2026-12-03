import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/surface.dart';

void main() {
  group('B-SCROLL', () {
    // B-SCROLL-5, K2, K3: opening 300,000 lines shapes at most R lines,
    // joins nothing and sends the text once.
    testWidgets('open', (t) async {
      const n = 300000;
      final raw = codeLines(n);
      // K2: unwrapped, read-only.
      final flat = testController(raw);
      await pumpCode(t, flat, wrap: false);
      testExecutor.flush();
      await t.pump();
      expect(CodeTextStats.linesShaped, lessThanOrEqualTo(surfaceBudget));
      // The number digits count too: 10 single-glyph paragraphs for each
      // of the two number styles (B.2.7, B.15).
      expect(
        CodeTextStats.paragraphsBuilt,
        lessThanOrEqualTo(surfaceBudget + 20),
      );
      expect(CoreStats.unitsJoined, 0);
      expect(CoreStats.workerFullTexts, 1);
      expect(CodeTextStats.platformTextSent, 0);
      await t.pumpWidget(const SizedBox());

      // K3: wrapped at 40, 100 and 160 columns.
      for (final columns in [40, 100, 160]) {
        // A probe of as many lines measures the gutter and the advance;
        // the counts start with the controller of the view measured.
        final probe = testController('\n' * (n - 1));
        await pumpCode(t, probe, wrap: false);
        final box = codeBox(t);
        final width =
            box.geometry!.gutter.right + columns * box.metrics!.narrowAdvance;
        await t.pumpWidget(const SizedBox());
        testExecutor.flush();
        CodeTextStats.reset();
        CodeText.debugDeterministicCaret = true;
        final c = testController(raw);
        // The model estimates once at the unmeasured metrics before any
        // view (B.2.2); K3's two sources count from the view on.
        expect(CoreStats.rowsEstimated, n);
        CoreStats.rowsEstimated = 0;
        CoreStats.indexWrites = 0;
        await pumpCode(t, c, size: Size(width, testSurface.height));
        expect(codeBox(t).geometry!.gutter.right, box.geometry!.gutter.right);
        testExecutor.flush();
        await t.pump();
        expect(CodeTextStats.linesShaped, greaterThan(0));
        expect(CodeTextStats.linesShaped, lessThanOrEqualTo(surfaceBudget));
        expect(CoreStats.rowsEstimated, lessThanOrEqualTo(2 * n));
        // 2 × (2n + 2B) with B ≤ n / 32.
        expect(CoreStats.indexWrites, lessThanOrEqualTo(1237500));
        await t.pumpWidget(const SizedBox());
      }
    });
  });
}
