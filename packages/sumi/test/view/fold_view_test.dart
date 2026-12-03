import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/render/fold_geometry.dart';
import 'package:sumi/src/render/painters/chip_painter.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/fakes.dart';
import '../support/widget/folds.dart';
import '../support/widget/paint.dart';
import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

/// The width of `…` with its 6 px each side, at most: the chip's (B.8.2).
const double _chipMost = 12.0 + 6 + 6;

/// The rounded rects drawn in [fill] where [line]'s chip can be: after
/// its last row's glyphs, or on the row below its rows (its own row).
/// Selection and mark boxes over the text are left out.
List<Rect> _chipsOn(WidgetTester t, int line, Color fill) {
  final p = pieceOf(t, line)!;
  final textLeft = codeBox(t).geometry!.textLeft;
  final bottom = p.top + p.rows * 17;
  return [
    for (final call in recordPaint(t))
      if (drawsIn(call, fill))
        if (call.invocation.positionalArguments.first case final RRect r)
          if ((r.top >= p.top &&
                  r.top < bottom &&
                  r.left >= textLeft + p.layout.widthPx) ||
              (r.top >= bottom && r.top < bottom + 17))
            r.outerRect,
  ];
}

void main() {
  group('B-FOLD-1', () {
    // A bracket fold hides header + 1 .. closer - 1, its closer shown on
    // the row under the header; an indent fold hides to its block's last
    // line.
    testWidgets('what hides', (t) async {
      final c = await pumpScanned(t, goFolds);
      final header = rowY(t, 2);
      expect(c.fold(2), isTrue);
      await t.pump();
      for (final hidden in [3, 4, 5]) {
        expect(pieceOf(t, hidden), isNull, reason: 'line $hidden hides');
      }
      expect(rowY(t, 2), header);
      expect(rowY(t, 6), header + 17, reason: 'the closer under the header');

      final p = await pumpScanned(t, pythonFolds, language: 'python');
      expect(p.fold(0), isTrue);
      await t.pump();
      expect(pieceOf(t, 1), isNull);
      expect(pieceOf(t, 2), isNull);
      expect(rowY(t, 3), rowY(t, 0) + 17, reason: 'the blank goes below');
    });
  });

  group('B-FOLD-4', () {
    // The chip is painted after the header's last glyph: x = the row's
    // width + 4, `lh − 4` high and centred on the row, in `foldChip`.
    testWidgets('the chip after the last glyph', (t) async {
      final c = await pumpScanned(t, goFolds);
      c.fold(2);
      await t.pump();
      final theme = testTheme();
      final chips = _chipsOn(t, 2, theme.foldChip);
      expect(chips, hasLength(1));
      final chip = chips.single;
      final p = pieceOf(t, 2)!;
      final textLeft = codeBox(t).geometry!.textLeft;
      expect(chip.left, textLeft + p.layout.widthPx + 4);
      expect(chip.height, 17 - 4);
      expect(chip.center.dy, p.top + 17 / 2);
      expect(chip.width, lessThanOrEqualTo(_chipMost));
      expect(c.document.lineText(2), endsWith('{'), reason: 'no "…" added');
      // The pill holds one glyph, U+2026, drawn inside it.
      expect(chipGlyph, '\u2026');
      final glyphs = [
        for (final call in recordPaint(t))
          if (call.invocation.memberName == #drawParagraph)
            if (call.invocation.positionalArguments case [
              final ui.Paragraph text,
              final Offset at,
            ])
              if (chip.contains(at + Offset(text.maxIntrinsicWidth / 2, 8)))
                text,
      ];
      expect(glyphs, hasLength(1), reason: 'the chip\'s "…" is drawn');
      final text = glyphs.single;
      expect(text.getPositionForOffset(const Offset(1e4, 8)).offset, 1);
      expect(text.maxIntrinsicWidth, lessThanOrEqualTo(chip.width - 2 * 6));
    });

    // The chip takes a row of its own only when it does not fit after
    // the header's last glyph (wrap on); the index then holds
    // `own + chipRow` rows for the header.
    testWidgets('chip row', (t) async {
      // A probe view tells the glyph advance and the wrap width.
      final probe = testController('a');
      await pumpCode(t, probe);
      final advance = pieceOf(t, 0)!.layout.widthPx;
      final width = codeBox(t).geometry!.wrapWidth;
      final fill = (width / advance).floor();
      // A header of exactly one full row: `…` cannot follow it.
      final full = '${'a' * (fill - 2)} {';
      final raw = '$full\n\tvalue()\n}\nshort {\n\tvalue()\n}';
      final c = await pumpScanned(t, raw);
      final rows = modelOf(c).rows;
      expect(rows.ownRows(0), 1, reason: 'the header fills one row');
      c
        ..fold(0)
        ..fold(3);
      await t.pump();
      expect(rows.displayRows(0), rows.ownRows(0) + 1, reason: 'own row');
      expect(rows.displayRows(3), rows.ownRows(3), reason: 'it fits');
      final theme = testTheme();
      final own = _chipsOn(t, 0, theme.foldChip).single;
      expect(own.left, codeBox(t).geometry!.textLeft);
      expect(own.center.dy, rowY(t, 0) + 17 + 17 / 2);
      expect(rowY(t, 2), rowY(t, 0) + 2 * 17, reason: 'the closer below');
      // A click on the chip row away from the pill is the header's: the
      // caret goes to its end, not to the closer's line.
      final box = codeBox(t);
      await click(t, box.localToGlobal(Offset(own.right + 200, own.center.dy)));
      expect(c.selection.primary.head, c.document.lineEnd(0));
      expect(c.folds.at(0), isNotNull);
      // Unfolded, the row goes again.
      c.unfold(0);
      await t.pump();
      expect(rows.displayRows(0), rows.ownRows(0));
    });

    // B-FOLD-3: a header's chip row goes with its fold even when the
    // header is out of view, by Unfold all or by an unfold, so the rows
    // stay the naive sum.
    testWidgets('chip row out of view', (t) async {
      // As many lines as below, so the number column is as wide.
      final probe = testController('a${'\n' * 205}');
      await pumpCode(t, probe);
      final advance = pieceOf(t, 0)!.layout.widthPx;
      final fill = (codeBox(t).geometry!.wrapWidth / advance).floor();
      final full = '${'a' * (fill - 2)} {';
      final raw = [
        for (var i = 0; i < 2; i++) ...[full, '\tvalue()', '}'],
        for (var i = 0; i < 200; i++) 'var tail$i = $i',
      ].join('\n');
      final c = await pumpScanned(t, raw);
      final rows = modelOf(c).rows;
      for (final unfold in [c.unfoldAll, () => c.unfold(3)]) {
        c
          ..fold(0)
          ..fold(3);
        await t.pump();
        expect(rows.displayRows(0), rows.ownRows(0) + 1, reason: 'own row');
        verticalOf(t).jumpTo(150 * 17);
        await t.pump();
        expect(pieceOf(t, 0), isNull, reason: 'the header is out of view');
        unfold();
        await t.pump();
        if (c.folds.at(0) != null) c.unfold(0);
        await t.pump();
        expect(rows.displayRows(3), rows.ownRows(3));
        expect(rows.displayRows(0), rows.ownRows(0));
        expect(rows.totalRows, 206);
        verticalOf(t).jumpTo(0);
        await t.pump();
      }
    });
  });

  group('B-FOLD-4 (unwrapped)', () {
    // Scrolled fully right, unwrapped, the widest line's chip shows whole
    // inside the text area.
    testWidgets('chip of the widest line at the full scroll', (t) async {
      final raw = 'func wide() { // ${'x' * 160}\n\tgo()\n}\nvar tail = 1';
      final c = await pumpScanned(t, raw, wrap: false);
      c.fold(0);
      await t.pump();
      final h = horizontalOf(t)..jumpTo(horizontalOf(t).maxScrollExtent);
      await t.pump();
      expect(h.pixels, greaterThan(0));
      final box = codeBox(t);
      final chip = chipBoxOf(
        pieceOf(t, 0)!,
        modelOf(c),
        box.geometry!,
        box.metrics!,
        wrap: false,
      )!;
      expect(chip.right, lessThanOrEqualTo(box.geometry!.textArea.right));
      expect(_chipsOn(t, 0, testTheme().foldChip), hasLength(1));
    });
  });

  group('B-FOLD-7', () {
    // A hit inside a folded block gives its chip `hit`; with none it is
    // `foldChip`; the current match inside opens the fold (reveal).
    testWidgets('chip fills', (t) async {
      final marks = FakeMarks({
        4: [(1, 6)],
      });
      final c = await pumpScanned(t, goFolds, marks: [marks]);
      c
        ..fold(2)
        ..fold(8);
      await t.pump();
      final theme = testTheme();
      expect(_chipsOn(t, 2, theme.hit), hasLength(1), reason: 'a hit inside');
      expect(_chipsOn(t, 8, theme.foldChip), hasLength(1), reason: 'none');
      expect(_chipsOn(t, 8, theme.hit), isEmpty);
      // The marks change: the chip fills follow with no layout.
      marks
        ..hits = {
          9: [(1, 5)],
        }
        ..changed();
      final cycles = CodeTextStats.layoutCycles;
      await t.pump();
      expect(CodeTextStats.layoutCycles, cycles);
      expect(_chipsOn(t, 8, theme.hit), hasLength(1));
      expect(_chipsOn(t, 2, theme.foldChip), hasLength(1));
      // The current match inside opens its fold.
      final start = c.document.lineStart(9) + 1;
      c.reveal(CodeRange(start, start + 5), select: true);
      await t.pump();
      expect(c.folds.at(8), isNull);
      expect(pieceOf(t, 9), isNotNull);
    });

    // A selection over the hidden lines fills the chip with the
    // selection's fill (B.6.1).
    testWidgets('a selection covering a fold fills its chip', (t) async {
      final c = await pumpScanned(t, goFolds);
      c.fold(2);
      final d = c.document;
      c.selection = CodeSelection.single(
        SelectionRange(d.lineStart(2), d.lineStart(7)),
      );
      await t.pump();
      final theme = testTheme();
      expect(c.folds.at(2), isNotNull, reason: 'its ends are shown');
      expect(_chipsOn(t, 2, theme.selectionUnfocused), hasLength(1));
    });
  });
}
