import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/folds.dart';
import '../support/widget/paint.dart';
import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

/// The chevron strokes drawn in [color] inside the fold column.
List<Rect> _chevrons(WidgetTester t, Color color) {
  final fold = codeBox(t).geometry!.gutter.fold;
  return [
    for (final r in strokesIn(recordPaint(t), color))
      if (fold.inflate(0.75).contains(r.center)) r,
  ];
}

/// The chevron drawn on [line]'s first row in [color], as one box (its
/// strokes' bounds together), or null.
Rect? _chevronOn(WidgetTester t, int line, Color color) {
  final top = rowY(t, line);
  Rect? out;
  for (final r in _chevrons(t, color)) {
    if (r.center.dy < top || r.center.dy >= top + 17) continue;
    out = out == null ? r : out.expandToInclude(r);
  }
  return out;
}

void main() {
  group('B-FOLD-5', () {
    // `›` always shows on a folded header; `⌄` only while the pointer is
    // anywhere over the gutter; the text never moves when either shows.
    testWidgets('chevrons', (t) async {
      final c = await pumpScanned(t, goFolds);
      final theme = testTheme();
      c.fold(8);
      await t.pump();
      final textLeft = codeBox(t).geometry!.textLeft;
      expect(_chevronOn(t, 8, theme.foldChevronFolded), isNotNull);
      expect(_chevrons(t, theme.foldChevron), isEmpty, reason: 'no hover');

      final p = await mouse(t);
      final box = codeBox(t);
      final numbers = box.geometry!.gutter.numbers;
      await hoverTo(t, p, box.localToGlobal(Offset(numbers.center.dx, 4)));
      expect(_chevronOn(t, 2, theme.foldChevron), isNotNull);
      expect(_chevronOn(t, 8, theme.foldChevronFolded), isNotNull);
      expect(_chevronOn(t, 0, theme.foldChevron), isNull, reason: 'no range');
      expect(codeBox(t).geometry!.textLeft, textLeft);

      // Over the text, the open ones go; the folded one stays.
      await hoverTo(t, p, box.localToGlobal(Offset(textLeft + 40, 4)));
      expect(_chevrons(t, theme.foldChevron), isEmpty);
      expect(_chevronOn(t, 8, theme.foldChevronFolded), isNotNull);
      expect(codeBox(t).geometry!.textLeft, textLeft);
    });

    // A chevron stays exactly where it is when pressed: the folded `›`
    // sits in the same box, centred on the same point, as the open `⌄`.
    testWidgets('a pressed chevron stays put', (t) async {
      final c = await pumpScanned(t, goFolds);
      final theme = testTheme();
      final p = await mouse(t);
      await hoverTo(t, p, chevronPoint(t, 2));
      final open = _chevronOn(t, 2, theme.foldChevron)!;
      c.toggleFold(2);
      await t.pump();
      final folded = _chevronOn(t, 2, theme.foldChevronFolded)!;
      expect((folded.center.dx - open.center.dx).abs(), lessThan(1));
      expect((folded.center.dy - open.center.dy).abs(), lessThan(1));
      final fold = codeBox(t).geometry!.gutter.fold;
      expect(fold.contains(folded.center), isTrue);
    });

    // Hovering a chevron tints its range's rows with `foldHover`, a fill
    // over the text area, never a stripe; the tint goes with the pointer.
    testWidgets('a hovered chevron tints its range', (t) async {
      await pumpScanned(t, goFolds);
      final theme = testTheme();
      final p = await mouse(t);
      await hoverTo(t, p, chevronPoint(t, 2));
      final tint = rectsIn(recordPaint(t), theme.foldHover);
      expect(tint, isNotEmpty);
      final all = tint.reduce((a, b) => a.expandToInclude(b));
      final textArea = codeBox(t).geometry!.textArea;
      expect(all.left, textArea.left, reason: 'across the text, a fill');
      expect(all.width, textArea.width);
      expect(all.top, rowY(t, 2));
      expect(all.bottom, rowY(t, 5) + 17);
      // The pointer away from the chevron: no tint.
      await hoverTo(t, p, chevronPoint(t, 0));
      expect(rectsIn(recordPaint(t), theme.foldHover), isEmpty);
    });

    // Under an Overlay, the pointer resting on an open chevron, a folded
    // chevron or a chip, well past a tooltip's wait, shows no tooltip:
    // the arrows and the chip's `…` say what they do, and a tip would
    // cover the code. The hover still lands on each.
    testWidgets('no tooltips', (t) async {
      final c = testController(goFolds, language: 'go');
      await pumpOnSurface(
        t,
        Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (_) => CodeText(controller: c, theme: testTheme()),
            ),
          ],
        ),
      );
      await settleWork(t);
      c.fold(8);
      await t.pump();
      final box = codeBox(t);
      final end = c.document.lineText(8).length;
      final p = await mouse(t);
      for (final (what, at, chevron) in [
        ('open chevron', chevronPoint(t, 2), 2),
        ('folded chevron', chevronPoint(t, 8), 8),
        ('chip', globalAt(t, 8, end, dx: 4 + 6), null),
      ]) {
        await hoverTo(t, p, at);
        for (var i = 0; i < 20; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(box.foldHover.chevron, chevron, reason: what);
        if (chevron == null) {
          expect(box.foldChipAt(box.globalToLocal(at)), 8, reason: what);
        }
        expect(find.byType(RawTooltip), findsNothing, reason: what);
        expect(find.textContaining('Fold'), findsNothing, reason: what);
        expect(find.textContaining('line'), findsNothing, reason: what);
      }
    });

    // Rows moving under a resting pointer (a wheel scroll, a fold from a
    // key) move the hover with them: the chevron hovered and its tint
    // are the ones under the pointer, not the ones it first rested on.
    testWidgets('the hover follows rows under a still pointer', (t) async {
      final raw = [
        for (var i = 0; i < 60; i++) ...['func step$i() {', '\tgo$i()', '}'],
      ].join('\n');
      final c = await pumpScanned(t, raw);
      final box = codeBox(t);
      final p = await mouse(t);
      final at = chevronPoint(t, 9);
      await hoverTo(t, p, at);
      expect(box.foldHover.chevron, 9);
      Future<void> under(int? line) async {
        await t.pump();
        final local = box.globalToLocal(at);
        expect(box.foldChevronAt(local), line);
        expect(box.foldHover, box.foldHoverAt(local));
      }

      await t.sendEventToBinding(p.scroll(const Offset(0, 3 * 17)));
      await under(12);
      final theme = testTheme();
      final tint = rectsIn(recordPaint(t), theme.foldHover);
      expect(tint, isNotEmpty);
      expect(tint.first.top, rowY(t, 12), reason: 'the tint follows');
      // Line 3's fold hides line 4: line 13, heading nothing, comes under.
      c.fold(3);
      await under(null);
      expect(rectsIn(recordPaint(t), theme.foldHover), isEmpty);
    });

    // An unwrapped long header scrolled right, its chunk 0 out of view,
    // keeps its folded chevron, and a press on it unfolds.
    testWidgets('a long header scrolled right', (t) async {
      final raw = 'func long() { // ${'x' * 9000}\n\tgo()\n}\nvar tail = 1';
      final c = await pumpScanned(t, raw, wrap: false);
      c.fold(0);
      await t.pump();
      final h = horizontalOf(t)..jumpTo(horizontalOf(t).maxScrollExtent / 2);
      await t.pump();
      expect(h.pixels, greaterThan(0));
      expect(pieceOf(t, 0)!.chunk, greaterThan(0), reason: 'chunk 0 is out');
      expect(_chevronOn(t, 0, testTheme().foldChevronFolded), isNotNull);
      final box = codeBox(t);
      expect(box.foldChevronAt(box.globalToLocal(chevronPoint(t, 0))), 0);
      await click(t, chevronPoint(t, 0));
      expect(c.folds.at(0), isNull);
    });

    // A hover moves nothing and builds nothing: it re-records the content
    // once, with no layout.
    testWidgets('a hover lays out nothing', (t) async {
      await pumpScanned(t, goFolds);
      final p = await mouse(t);
      final cycles = CodeTextStats.layoutCycles;
      final records = CodeTextStats.contentRecords;
      final built = CodeTextStats.paragraphsBuilt;
      await hoverTo(t, p, chevronPoint(t, 2));
      expect(CodeTextStats.layoutCycles, cycles);
      expect(CodeTextStats.contentRecords, records + 1);
      expect(CodeTextStats.paragraphsBuilt, built);
    });
  });
}
