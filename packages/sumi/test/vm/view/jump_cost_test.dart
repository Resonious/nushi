import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/surface.dart';

/// b for 300,000 lines at the floor of 32 lines a block (K5).
const _b = 14;

void main() {
  group('B-SCROLL', () {
    // B-SCROLL-3, K5: ⌘↓, goTo(299999) and back to line 0 each shape at
    // most 2R lines and read the index at most 4 × (b + 128) a layout.
    testWidgets('jump end and back', (t) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final c = testController(codeLines(300000));
      await pumpCode(t, c, focusNode: focus);
      focus.requestFocus();
      await t.pump();

      Future<void> jump(Future<void> Function() go) async {
        CodeTextStats.reset();
        CodeText.debugDeterministicCaret = true;
        await go();
        await t.pump();
        expect(CodeTextStats.linesShaped, lessThanOrEqualTo(2 * surfaceBudget));
        final layouts = CodeTextStats.layoutCycles;
        expect(
          CoreStats.indexReads,
          lessThanOrEqualTo(layouts * 4 * (_b + 128)),
        );
      }

      await jump(() async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      });
      final v = verticalOf(t);
      expect(v.pixels, v.maxScrollExtent);
      await jump(() async => c.goTo(0));
      expect(c.place.topLine, 0);
      await jump(() async => c.goTo(299999));
      await jump(() async => c.goTo(0));
      expect(v.pixels, 0);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    // B-SCROLL-4, K8: a thumb drag end to end in 10 steps shapes at most
    // 10 × R lines, the same at 3,000 and 300,000 lines.
    testWidgets('thumb drag', (t) async {
      Future<int> drag(int n) async {
        final c = testController(codeLines(n));
        await pumpCode(t, c);
        final v = verticalOf(t);
        CodeTextStats.reset();
        CodeText.debugDeterministicCaret = true;
        for (var step = 1; step <= 10; step++) {
          v.jumpTo(v.maxScrollExtent * step / 10);
          await t.pump();
        }
        return CodeTextStats.linesShaped;
      }

      final small = await drag(3000);
      final big = await drag(300000);
      expect(small, lessThanOrEqualTo(10 * surfaceBudget));
      expect(big, small);
    });
  }, skip: 'lane (b)');
}
