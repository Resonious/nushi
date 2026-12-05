import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/fakes.dart';
import '../support/widget/keys.dart';
import '../support/widget/paint.dart';
import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

/// A long line of 4,500 letters with no space, cut into two chunks at
/// 2,048, then short lines.
final String _text = '${'abcdefghij' * 450}\n${codeLines(40)}';

/// The long line's length.
const int _long = 4500;

/// Where the long line's second chunk starts.
const int _edge = 2048;

/// The view of [_text], focused, and the columns a row holds: the text
/// breaks only by width, so row r holds columns `r × columns` on.
Future<(CodeTextController, int)> _open(
  WidgetTester t, {
  List<MarkSource> marks = const [],
  List<GutterColumn> gutters = const [],
}) async {
  final c = testController(_text);
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await pumpCode(t, c, focusNode: focus, marks: marks, gutters: gutters);
  focus.requestFocus();
  await t.pump();
  await t.pump();
  final first = codeBox(t).rowsInView.pieces.first.layout;
  final columns = first.offsetAt(const Offset(1e6, 1)).column;
  expect(_edge % columns, isNot(0), reason: 'the edge is inside a row');
  return (c, columns);
}

/// The global point a quarter into the cell of [column] of line 0, whose
/// rows are `columns` wide.
Offset _at(WidgetTester t, int column, int columns) {
  final box = codeBox(t);
  final g = box.geometry!;
  final advance = box.metrics!.narrowAdvance;
  final x = g.textLeft + (column % columns + 0.25) * advance;
  final y = g.rowTop(column ~/ columns) + g.lineHeight / 2;
  return box.localToGlobal(Offset(x, y));
}

void main() {
  // B.2.4 (ruling 2026-12-03): the second chunk goes on along the row
  // the first ends on, and everything that thinks in rows agrees.
  group('a chunk edge inside a row', () {
    testWidgets('the row is shared, the second chunk from its lead', (t) async {
      final (_, columns) = await _open(t);
      final pieces = codeBox(t).rowsInView.pieces;
      final second = pieces.firstWhere((p) => p.chunk == 1);
      final first = pieces.firstWhere((p) => p.chunk == 0);
      final advance = codeBox(t).metrics!.narrowAdvance;
      expect(second.row, first.row + first.rows - 1);
      expect(second.layout.lead, closeTo((_edge % columns) * advance, 0.5));
      expect(first.rows + second.rows - 1, (_long / columns).ceil());
    });

    testWidgets('clicks either side of the lead', (t) async {
      final (c, columns) = await _open(t);
      await click(t, _at(t, _edge - 1, columns));
      expect(c.selection.primary.head, _edge - 1);
      await click(t, _at(t, _edge + 2, columns));
      expect(c.selection.primary.head, _edge + 2);
    });

    testWidgets('up and down keep the column across the edge', (t) async {
      final (c, columns) = await _open(t);
      for (final start in [
        _edge - columns - 3,
        _edge - 3,
        _edge + 3,
        _edge + columns - 3,
      ]) {
        caretAt(c, start);
        await t.pump();
        await press(t, LogicalKeyboardKey.arrowDown);
        expect(c.selection.primary.head, start + columns, reason: '$start');
        await press(t, LogicalKeyboardKey.arrowUp);
        expect(c.selection.primary.head, start, reason: '$start');
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('the shared row has one start and one end', (t) async {
      final (c, columns) = await _open(t);
      final rowStart = _edge - _edge % columns;
      for (final from in [_edge - 1, _edge + 1]) {
        caretAt(c, from);
        await t.pump();
        await press(t, LogicalKeyboardKey.arrowLeft, meta: true);
        expect(c.selection.primary.head, rowStart, reason: '$from');
        caretAt(c, from);
        await t.pump();
        await press(t, LogicalKeyboardKey.arrowRight, meta: true);
        expect(c.selection.primary.head, rowStart + columns, reason: '$from');
        expect(c.selection.primary.bias, CaretBias.upstream);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('selection and find marks meet at the lead', (t) async {
      final theme = testTheme();
      final marks = FakeMarks({
        0: [(_edge - 4, _edge + 4)],
      });
      final (c, _) = await _open(t, marks: [marks]);
      c.selection = const CodeSelection.single(
        SelectionRange(_edge - 6, _edge + 6),
      );
      await t.pump();
      final advance = codeBox(t).metrics!.narrowAdvance;
      final calls = recordPaint(t);
      final selected = rectsIn(calls, theme.selection)
        ..sort((a, b) => a.left.compareTo(b.left));
      expect(selected, isNotEmpty);
      for (final r in selected) {
        expect(r.top, selected.first.top, reason: 'one row');
      }
      for (var i = 1; i < selected.length; i++) {
        expect(selected[i].left, closeTo(selected[i - 1].right, 0.5));
      }
      final width = selected.last.right - selected.first.left;
      expect(width, closeTo(12 * advance, 0.5));
      // The hit is one box, as on a row of one chunk.
      final hit = rectsIn(calls, theme.hit).single;
      expect(
        hit.width,
        closeTo(8 * advance + 2 * CodeTextTheme.markInflate, 0.5),
      );
    });

    testWidgets("gutter rows and the lines' rect count the row once", (
      t,
    ) async {
      final column = FakeColumn();
      final (c, columns) = await _open(t, gutters: [column]);
      final lh = codeBox(t).geometry!.lineHeight;
      final rows = (_long / columns).ceil();
      final painted = column.painted.last;
      expect(painted[0].height, rows * lh);
      expect(painted[1].top, painted[0].top + rows * lh);
      expect(c.globalRectOfLines(0, 0)!.height, rows * lh);
      expect(rowY(t, 1), rows * lh);
    });

    // B-WRAP-2's anchor on a long line: the top row's first character
    // stays on the top row through a resize, past the edge too.
    testWidgets('a resize keeps the top row past the edge', (t) async {
      final (c, columns) = await _open(t);
      final lh = codeBox(t).geometry!.lineHeight;
      final wrapWidth = codeBox(t).geometry!.wrapWidth;
      verticalOf(t).jumpTo((_edge ~/ columns + 2) * lh);
      await t.pump();
      var first = codeBox(t).hitTextAt(const Offset(-1e3, 1))!.offset;
      expect(first, greaterThan(_edge));
      for (final width in [700.0, 1000.0]) {
        await pumpCode(t, c, size: Size(width, testSurface.height));
        final box = codeBox(t);
        final start = box.hitTextAt(const Offset(-1e3, 1))!.offset;
        final end = box.hitTextAt(const Offset(1e6, 1))!.offset;
        expect(first, inInclusiveRange(start, end - 1), reason: '$width');
        first = start;
      }
      // Back at the width it opened at, the rows are the ones it opened
      // with: a full row holds the same columns.
      expect(codeBox(t).geometry!.wrapWidth, wrapWidth);
      final start = codeBox(t).hitTextAt(const Offset(-1e3, 1))!.offset;
      final end = codeBox(t).hitTextAt(const Offset(1e6, 1))!.offset;
      expect(end - start, columns);
      expect(start % columns, 0, reason: 'rows as one paragraph has them');
    });
  });
}
