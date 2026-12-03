import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

/// Lines that wrap, so a line not yet laid out has only an estimate.
String _wrapping(int n) => [
  for (var i = 0; i < n; i++)
    'final item$i = ${List.filled(20 + i % 7, 'part$i').join(' + ')};',
].join('\n');

void main() {
  group('B-SCROLL', () {
    // B-SCROLL-7: a reveal lands in one layout, 0.3 down, no retries.
    testWidgets('one frame', (t) async {
      final c = testController(_wrapping(20000));
      await pumpCode(t, c);
      const line = 15000;
      final start = c.document.lineStart(line) + 40;
      final answer = c.reveal(CodeRange(start, start + 5), select: true);
      expect(answer, Revealed.shown);
      CodeTextStats.layoutCycles = 0;
      await t.pump();
      expect(CodeTextStats.layoutCycles, lessThanOrEqualTo(2));
      final piece = pieceOf(t, line)!;
      final caret = piece.layout.caretRect(40, CaretBias.downstream);
      expect(piece.top + caret.top, (0.3 * testSurface.height).roundToDouble());
      expect(c.selection.primary.range, CodeRange(start, start + 5));
    });

    // B-SCROLL-8: at scroll 0 under clearOf the host is asked for room;
    // a padding.top change keeps the line still.
    testWidgets('needs room', (t) async {
      final c = testController(codeLines(400));
      await pumpCode(t, c);
      final range = CodeRange(0, c.document.lineEnd(0));
      const bar = Rect.fromLTWH(0, 0, 1000, 40);
      expect(c.reveal(range, clearOf: bar), Revealed.needsRoom);
      await t.pump();
      final y = rowY(t, 0);
      await pumpCode(t, c, padding: const EdgeInsets.only(top: 40));
      expect(rowY(t, 0), y + 40);
      expect(c.reveal(range, clearOf: bar), Revealed.shown);
      await t.pump();
      expect(rowY(t, 0), y + 40);
    });
  }, skip: 'lane (b)');
}
