import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/paint.dart';
import '../support/widget/surface.dart';

/// The x of each call drawn in [color]: the first point or rect it takes.
List<double> _xs(List<RecordedInvocation> calls, Color color) => [
  for (final c in calls)
    if (paintOf(c)?.color == color)
      switch (c.invocation.positionalArguments.first) {
        final Offset o => o.dx,
        final Rect r => r.center.dx,
        final RRect r => r.center.dx,
        final Path p => p.getBounds().center.dx,
        _ => double.nan,
      },
];

/// The box x range of column [column] of line [line].
(double, double) _cell(WidgetTester t, int line, int column) {
  final box = codeBox(t);
  final p = box.rowsInView.pieces.firstWhere((p) => p.line == line);
  final x = box.geometry!.textLeft + p.left;
  return (
    x + p.layout.caretRect(column, CaretBias.downstream).left,
    x + p.layout.caretRect(column + 1, CaretBias.downstream).left,
  );
}

void main() {
  group('B-PAINT-8', () {
    // A dot per space and an arrow per tab, at the glyph's laid-out x,
    // only when on; never in the copied text.
    testWidgets('marks at glyph x', (t) async {
      const raw = 'a b\tc  d';
      final c = testController(raw);
      await pumpCode(t, c);
      final color = testTheme().whitespace;
      expect(_xs(recordPaint(t), color), isEmpty, reason: 'off');
      await pumpCode(t, c, whitespace: true);
      final xs = _xs(recordPaint(t), color);
      final cells = [
        for (final col in [1, 3, 5, 6]) _cell(t, 0, col),
      ];
      expect(xs, hasLength(cells.length));
      for (final (i, x) in xs.indexed) {
        expect(
          x,
          inInclusiveRange(cells[i].$1, cells[i].$2),
          reason: 'mark $i',
        );
      }
      c.selectAll();
      expect(c.selectedText, raw);
    });

    // A full-cell outlined square per U+3000 and an open circle per source
    // U+00A0.
    testWidgets('ideographic and no-break spaces marked', (t) async {
      final c = testController('a　b\na\u00A0b');
      await pumpCode(t, c, whitespace: true);
      final calls = recordPaint(t);
      final color = testTheme().whitespace;
      final square = rectsIn(calls, color).first;
      final (left, right) = _cell(t, 0, 1);
      expect(square.left, closeTo(left, 1));
      expect(square.right, closeTo(right, 1));
      expect(
        calls.where(
          (c) =>
              c.invocation.memberName == #drawCircle &&
              paintOf(c)?.style == PaintingStyle.stroke,
        ),
        hasLength(1),
      );
    });

    // Special marks show whether whitespace marks are on or not (B-D3):
    // a filled box per bidi character, a bar per zero-width one.
    testWidgets('special marks always show', (t) async {
      final c = testController('a\u202Ebcd\u202Cx\na\u200Bb');
      await pumpCode(t, c);
      final theme = testTheme();
      final calls = recordPaint(t);
      expect(rectsIn(calls, theme.specialFill), hasLength(2));
      expect(rectsIn(calls, theme.special).length, greaterThanOrEqualTo(3));
    });
  }, skip: 'lane (d)');
}
