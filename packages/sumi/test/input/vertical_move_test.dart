import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-SEL', () {
    // B-SEL-3: ↓ from after 日本語 lands at the visually nearest cluster
    // of an ASCII line, by the pixel goal x (G4).
    testWidgets('goal x', (t) async {
      final c = testController('日本語の文\nabcdefghijklmnop\nxy');
      await pumpFocused(t, c);
      caretAt(c, 3);
      await t.pump();
      final pieces = codeBox(t).rowsInView.pieces;
      final x = pieces[0].layout.caretRect(3, CaretBias.downstream).left;
      var best = 0;
      var gap = double.infinity;
      for (var col = 0; col <= 16; col++) {
        final d =
            (pieces[1].layout.caretRect(col, CaretBias.downstream).left - x)
                .abs();
        if (d < gap) {
          gap = d;
          best = col;
        }
      }
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(c.selection.primary.head, c.document.lineStart(1) + best);
      // The goal x is kept across a shorter line and comes back.
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(c.selection.primary.head, c.document.length);
      await press(t, LogicalKeyboardKey.arrowUp);
      expect(c.selection.primary.head, c.document.lineStart(1) + best);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }, skip: 'lane (c)');
}
