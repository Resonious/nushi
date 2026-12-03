import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-PAINT-3', () {
    // K21: ten blinks re-record no content; only the caret changes.
    testWidgets('blink records only the caret', (t) async {
      CodeText.debugDeterministicCaret = false;
      final c = testController(codeLines(500));
      await pumpFocused(t, c);
      final box = codeBox(t);
      final records = CodeTextStats.contentRecords;
      final shown = <bool>[];
      for (var half = 0; half < 20; half++) {
        await t.pump(const Duration(milliseconds: 500));
        shown.add(box.caretBlink.value);
      }
      expect(CodeTextStats.contentRecords, records);
      expect(shown.where((s) => s).length, 10);
      expect(shown.where((s) => !s).length, 10);
      // Any caret move shows it at once and restarts the cycle.
      caretAt(c, 3);
      await t.pump();
      expect(box.caretBlink.value, isTrue);
      await t.pumpWidget(const SizedBox());
    });
  }, skip: 'lane (c)');
}
