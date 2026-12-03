import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/fakes.dart';
import '../support/widget/paint.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-GUT', () {
    // B-PAINT-6: sideways scroll of an unwrapped file never shows text
    // under the gutter: the gutter paints its background after the text.
    testWidgets('gutter covers scrolled text', (t) async {
      final c = testController(
        [for (var i = 0; i < 50; i++) 'x' * 400].join('\n'),
      );
      await pumpCode(t, c, wrap: false);
      horizontalOf(t).jumpTo(300);
      await t.pump();
      final calls = recordPaint(t);
      final gutter = codeBox(t).geometry!.gutterArea;
      // The text scrolled under the gutter: paragraphs drawn left of the
      // box's edge (line numbers are drawn inside the gutter).
      final lastText = calls.lastIndexWhere(
        (c) =>
            c.invocation.memberName == #drawParagraph &&
            (c.invocation.positionalArguments[1] as Offset).dx < 0,
      );
      final cover = calls.indexWhere(
        (c) =>
            paintOf(c)?.color == testTheme().background &&
            c.invocation.positionalArguments.first == gutter,
        lastText < 0 ? 0 : lastText,
      );
      expect(cover, greaterThan(lastText));
    });

    // B-GUT-1: code x is the same with an empty after column of 14 and
    // with none (ADR 0131).
    testWidgets('code x fixed', (t) async {
      final c = testController(codeLines(100));
      await pumpCode(t, c);
      final bare = codeBox(t).geometry!.textLeft;
      await pumpCode(t, c, gutters: [FakeColumn()]);
      expect(codeBox(t).geometry!.textLeft, bare);
    });

    // B-GUT-2: overlays exist in the same frame as the rows they cover.
    testWidgets('overlays in the same frame', (t) async {
      final c = testController(codeLines(3000));
      await pumpCode(t, c, gutters: [FakeColumn(overlays: true)]);
      for (final p in codeBox(t).rowsInView.pieces) {
        expect(find.byKey(ValueKey(('cell', p.line))), findsOneWidget);
      }
      verticalOf(t).jumpTo(17.0 * 1000);
      await t.pump();
      final first = codeBox(t).rowsInView.firstLine;
      expect(find.byKey(ValueKey(('cell', first))), findsOneWidget);
      expect(find.byKey(const ValueKey(('cell', 0))), findsNothing);
    });

    // B-GUT-3: a frame builds no number paragraph; 10,000 lines through
    // the view build the 20 digit paragraphs once.
    testWidgets('digits built once', (t) async {
      final c = testController(codeLines(12000));
      await pumpCode(t, c);
      final v = verticalOf(t);
      while (codeBox(t).rowsInView.lastLine < 10000) {
        v.jumpTo(v.pixels + testSurface.height);
        await t.pump();
      }
      expect(CodeTextStats.paragraphsBuilt - CodeTextStats.linesShaped, 20);
    });

    // B-GUT-4: the fold column is reserved before any range is known; a
    // range landing moves no glyph.
    testWidgets('fold column reserved', (t) async {
      final c = testController(codeLines(300), language: 'go');
      await pumpCode(t, c);
      final g = codeBox(t).geometry!;
      expect(g.gutter.fold.width, 12);
      final x = g.textLeft;
      await settleWork(t);
      expect(c.foldRanges.length, greaterThan(0));
      expect(codeBox(t).geometry!.textLeft, x);
    });

    // B-GUT-5: a column whose width changes after a notify moves the text
    // once: one layout, widthFor asked once.
    testWidgets('width change relays out once', (t) async {
      final c = testController(codeLines(300));
      final column = FakeColumn(width: 30);
      await pumpCode(t, c, gutters: [column]);
      final x = codeBox(t).geometry!.textLeft;
      final asked = column.widthAsked;
      final cycles = CodeTextStats.layoutCycles;
      column
        ..width = 44
        ..changed();
      await t.pump();
      expect(column.widthAsked, asked + 1);
      expect(CodeTextStats.layoutCycles, cycles + 1);
      expect(codeBox(t).geometry!.textLeft, x + 14);
    });
  });
}
