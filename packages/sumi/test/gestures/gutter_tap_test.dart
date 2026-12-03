import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/folds.dart';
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

  group('B-MOUSE-7 (S3)', () {
    // A click on a chevron toggles its fold, without the pointer having
    // hovered first; the header row keeps its screen y and the content
    // below moves (B.8.4); the pointer is `click` over it.
    testWidgets('chevron', (t) async {
      final c = await pumpScanned(t, goFolds);
      final header = rowY(t, 2);
      final closer = rowY(t, 6);
      await click(t, chevronPoint(t, 2));
      expect(c.folds.at(2), isNotNull);
      expect(rowY(t, 2), header);
      expect(rowY(t, 6), lessThan(closer));
      await click(t, chevronPoint(t, 2));
      expect(c.folds.at(2), isNull);
      expect(rowY(t, 6), closer);
      // A press on a line heading no range does nothing.
      await click(t, chevronPoint(t, 0));
      expect(c.folds.isEmpty, isTrue);
      expect(c.selection.primary.isEmpty, isTrue, reason: 'no line taken');
      final p = await mouse(t);
      await hoverTo(t, p, chevronPoint(t, 2));
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.click,
      );
    });

    // A click on a folded header's chip unfolds it; the pointer is
    // `click` over the chip.
    testWidgets('chip', (t) async {
      final c = await pumpScanned(t, goFolds);
      c.fold(8);
      await t.pump();
      final end = c.document.lineText(8).length;
      // Inside the pill: past the 4 px gap and its 6 px padding.
      final at = globalAt(t, 8, end, dx: 4 + 6);
      final p = await mouse(t);
      await hoverTo(t, p, at);
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.click,
      );
      await click(t, at);
      expect(c.folds.at(8), isNull);
      expect(pieceOf(t, 9), isNotNull);
    });
  }, skip: 'lane (a)');
}
