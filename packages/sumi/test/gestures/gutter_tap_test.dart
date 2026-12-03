import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/folds.dart';
import '../support/widget/keys.dart';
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

    // With the view focused, scrolled, and the caret on a line below in
    // view (the row the anchor rule holds), a chevron or chip press still
    // keeps the header's screen y; the rows below it move (B.8.4).
    testWidgets('press holds the header, not the caret', (t) async {
      final raw = [
        for (var i = 0; i < 8; i++) ...[
          'func step$i() {',
          for (var j = 0; j < 6; j++) '\tstep$i$j()',
          '}',
          '',
        ],
        for (var i = 0; i < 100; i++) 'var tail$i = $i',
      ].join('\n');
      final c = testController(raw, language: 'go');
      await pumpFocused(t, c);
      await settleWork(t);
      verticalOf(t).jumpTo(9 * 17);
      await t.pump();
      const header = 18;
      const below = 27;
      caretAt(c, c.document.lineStart(below));
      await t.pump();
      final y = rowY(t, header);
      final caretY = rowY(t, below);
      await click(t, chevronPoint(t, header));
      expect(c.folds.at(header), isNotNull);
      expect(rowY(t, header), y, reason: 'the header holds');
      expect(rowY(t, below), lessThan(caretY), reason: 'the rows below move');
      final end = c.document.lineText(header).length;
      await click(t, globalAt(t, header, end, dx: 4 + 6));
      expect(c.folds.at(header), isNull, reason: 'the chip unfolds');
      expect(rowY(t, header), y, reason: 'the header holds');
      expect(rowY(t, below), caretY);
    });

    // A number click, a triple click and a drag down the numbers on a
    // folded header take its hidden lines too, up to the next shown
    // line's start, and the fold stays shut (B.8.4).
    testWidgets('a folded header taken as a line', (t) async {
      final c = await pumpScanned(t, goFolds);
      c
        ..fold(2)
        ..fold(8);
      await t.pump();
      final d = c.document;
      final box = codeBox(t);
      final x = box.geometry!.gutter.numbers.center.dx;
      Offset number(int line) =>
          box.localToGlobal(Offset(x, rowY(t, line) + 8));
      final block = CodeRange(d.lineStart(2), d.lineStart(6));
      await click(t, number(2));
      expect(c.selection.primary.range, block);
      expect(c.folds.at(2), isNotNull, reason: 'the number click');
      await click(t, globalAt(t, 2, 3), count: 3);
      expect(c.selection.primary.range, block);
      expect(c.folds.at(2), isNotNull, reason: 'the triple click');
      final g = await t.startGesture(number(0), kind: PointerDeviceKind.mouse);
      await g.moveTo(number(8));
      await t.pump();
      await g.up();
      await t.pump(const Duration(milliseconds: 500));
      expect(c.selection.primary.range, CodeRange(0, d.lineStart(10)));
      expect(c.folds.at(8), isNotNull, reason: 'the drag');
    });

    // A click just left of a header's first character, in the fold
    // column's last pixels, puts the caret at the line's start and folds
    // nothing; the drawn chevron still toggles.
    testWidgets('a click against the text places the caret', (t) async {
      final c = await pumpScanned(t, goFolds);
      final box = codeBox(t);
      final g = box.geometry!;
      final y = rowY(t, 2) + 8;
      await click(t, box.localToGlobal(Offset(g.textLeft - 1, y)));
      expect(c.folds.isEmpty, isTrue);
      expect(c.selection.primary.head, c.document.lineStart(2));
      final p = await mouse(t);
      await hoverTo(t, p, box.localToGlobal(Offset(g.textLeft - 1, y)));
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.text,
      );
      await click(t, chevronPoint(t, 2));
      expect(c.folds.at(2), isNotNull);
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
  });
}
