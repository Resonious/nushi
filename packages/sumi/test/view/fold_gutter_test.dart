import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/render/fold_geometry.dart';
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

    // Under an Overlay, a chevron rested on says Fold or Unfold with the
    // key the host names, and a chip its hidden lines; the tip goes when
    // the pointer leaves.
    testWidgets('tooltips', (t) async {
      final c = testController(goFolds, language: 'go');
      await pumpOnSurface(
        t,
        Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (_) => CodeText(
                controller: c,
                theme: testTheme(),
                keys: CodeTextKeys(
                  tooltipFor: (key, words) =>
                      key == CodeKey.fold ? '$words (keys)' : words,
                ),
              ),
            ),
          ],
        ),
      );
      await settleWork(t);
      final p = await mouse(t);
      await hoverTo(t, p, chevronPoint(t, 2));
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('Fold (keys)'), findsOneWidget);
      await hoverTo(t, p, chevronPoint(t, 0));
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('Fold (keys)'), findsNothing);
      c.fold(8);
      await t.pump();
      await hoverTo(t, p, chevronPoint(t, 8));
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('Unfold'), findsOneWidget);
      final end = c.document.lineText(8).length;
      await hoverTo(t, p, globalAt(t, 8, end, dx: 4 + 6));
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('1 line'), findsOneWidget);
      await hoverTo(t, p, const Offset(999, 1019));
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('1 line'), findsNothing);
    });

    // A pointer resting anywhere on a chevron or a chip, its centre
    // included, keeps the tip: the bubble lies clear of the row and takes
    // no pointer, so the view sees no exit and the tip never blinks.
    testWidgets('a resting tooltip stays', (t) async {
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
      final g = box.geometry!;
      final chevron = chevronBox(g.gutter, rowY(t, 2), g.lineHeight);
      final chip = chipBoxOf(
        pieceOf(t, 8)!,
        modelOf(c),
        g,
        box.metrics!,
        wrap: box.wrap,
      )!;
      final p = await mouse(t);
      for (final (words, target, local) in [
        ('Fold', chevron, chevron.center),
        ('Fold', chevron, chevron.bottomCenter - const Offset(0, 1)),
        ('1 line', chip, chip.center),
      ]) {
        await hoverTo(t, p, box.localToGlobal(local));
        final hover = box.foldHover;
        for (var i = 0; i < 20; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(find.text(words), findsOneWidget, reason: '$words at $local');
        expect(box.foldHover, hover, reason: 'no exit at $local');
        final row = Rect.fromLTWH(0, target.top, g.size.width, g.lineHeight);
        final global = box.localToGlobal(row.topLeft) & row.size;
        expect(
          t.getRect(find.text(words)).overlaps(global),
          isFalse,
          reason: 'the bubble is clear of the row',
        );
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
