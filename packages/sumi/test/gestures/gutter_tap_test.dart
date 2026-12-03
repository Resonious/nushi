import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-MOUSE-7', () {
    // A click on a line number selects the line with its break (S2; the
    // chevron and the chip are S3's).
    testWidgets('gutter', (t) async {
      final c = testController('zero\none\ntwo\nthree\nfour\nfive\nsix');
      await pumpCode(t, c);
      final box = codeBox(t);
      final x = box.geometry!.gutter.numbers.center.dx;
      await click(t, box.localToGlobal(Offset(x, pieceOf(t, 5)!.top + 8)));
      expect(
        c.selection.primary.range,
        CodeRange(c.document.lineStart(5), c.document.lineStart(6)),
      );
    });

    // A drag down the numbers extends by lines; a shift-press on a number
    // keeps the anchor and takes that line in whole.
    testWidgets('gutter drag and shift', (t) async {
      final c = testController('zero\none\ntwo\nthree\nfour\nfive\nsix');
      await pumpCode(t, c);
      final box = codeBox(t);
      final x = box.geometry!.gutter.numbers.center.dx;
      Offset at(int line) => box.localToGlobal(Offset(x, rowY(t, line) + 8));
      final d = c.document;
      final g = await t.startGesture(at(1), kind: PointerDeviceKind.mouse);
      await g.moveTo(at(3));
      await t.pump();
      await g.up();
      await t.pump(const Duration(milliseconds: 500));
      expect(
        c.selection.primary.range,
        CodeRange(d.lineStart(1), d.lineStart(4)),
      );
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await click(t, at(5));
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(
        (c.selection.primary.anchor, c.selection.primary.head),
        (d.lineStart(1), d.lineStart(6)),
      );
    });
  });
}
