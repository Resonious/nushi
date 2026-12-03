import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/surface.dart';

void main() {
  group('B-WRAP', () {
    // B.5.1, B-WRAP-2: an unfocused view anchors on the first character
    // of the row at the top, not on its line's first row, so a resize
    // keeps that character on the top row.
    testWidgets('resize keeps the top row', (t) async {
      final line = '${List.filled(119, 'abcd').join(' ')} abcd';
      expect(line.length, 599);
      final c = testController(List.filled(200, line).join('\n'));
      await pumpCode(t, c);
      final narrow = codeBox(t).metrics!.narrowAdvance;
      double widthFor(int columns) =>
          codeBox(t).geometry!.gutter.right + columns * narrow;
      await pumpCode(t, c, size: Size(widthFor(100), testSurface.height));
      final rows = modelOf(c).rows;
      verticalOf(t).jumpTo((rows.rowOfLine(50) + 3) * 17.0);
      await t.pump();

      // The line and column of the row at the top.
      ({int line, int column, double y}) topRow() {
        final p = codeBox(t).rowsInView.pieces
            .firstWhere((p) => p.top + p.rows * 17 > 0);
        final rowIn = (-p.top / 17).floor().clamp(0, p.rows - 1);
        final at = p.layout.offsetAt(Offset(0, (rowIn + 0.5) * 17));
        return (line: p.line, column: at.column, y: p.top + rowIn * 17);
      }

      expect(topRow(), (line: 50, column: 300, y: 0.0));
      await pumpCode(t, c, size: Size(widthFor(40), testSurface.height));
      final p = codeBox(t).rowsInView.pieces.firstWhere((p) => p.line == 50);
      final y = p.top + p.layout.caretRect(300, CaretBias.downstream).top;
      expect(y, 0);
    });
  });
}
