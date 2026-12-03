import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/fakes.dart';
import '../../support/widget/surface.dart';

void main() {
  group('B-PAINT', () {
    // B-PAINT-1, K11's package half: typing a 10-character query over the
    // 81 rows in view builds each line's hit ink once, then nothing. The
    // theme's code does not read on the hit fill, so every line with a hit
    // has an ink paragraph to build.
    testWidgets('query builds once', (t) async {
      final c = testController(codeLines(3000));
      final marks = FakeMarks({});
      await pumpCode(t, c, marks: [marks], theme: contrastTheme());
      final inView = codeBox(t).rowsInView.pieces.length;
      final built = <int>[];
      for (var typed = 1; typed <= 10; typed++) {
        marks
          ..hits = {
            for (var l = 0; l < 3000; l++) l: [(0, typed)],
          }
          ..changed();
        await t.pump();
        built.add(CodeTextStats.inkParagraphsBuilt);
        // At most a budget of rows asked a frame: the first frame's,
        // then one a key.
        expect(
          marks.asked.length,
          lessThanOrEqualTo((typed + 1) * surfaceBudget),
        );
      }
      expect(inView, greaterThan(0));
      expect(built.first, inView, reason: 'one hit ink a line in view');
      expect(built.last, built.first, reason: 'later keys build nothing');
      // Stepping the current match adds the current fill once per line.
      for (var step = 0; step < 10; step++) {
        marks
          ..current = (step, 0)
          ..changed();
        await t.pump();
      }
      expect(CodeTextStats.inkParagraphsBuilt - built.last, 10);
      // Stepping back over the same lines builds nothing more.
      final stepped = CodeTextStats.inkParagraphsBuilt;
      for (var step = 9; step >= 0; step--) {
        marks
          ..current = (step, 0)
          ..changed();
        await t.pump();
      }
      expect(CodeTextStats.inkParagraphsBuilt, stepped);
    });

    // B-PAINT-2: a drag across 60 rows builds at most 60 ink paragraphs
    // (one a line newly on the selection fill) and no plain one.
    testWidgets('drag builds once per line', (t) async {
      final c = testController(codeLines(3000));
      await pumpCode(t, c, theme: contrastTheme());
      c.selection = const CodeSelection.single(SelectionRange(0, 2));
      await t.pump();
      CodeTextStats.paragraphsBuilt = 0;
      CodeTextStats.inkParagraphsBuilt = 0;
      for (var line = 1; line <= 60; line++) {
        c.selection = CodeSelection.single(
          SelectionRange(0, c.document.lineStart(line) + 2),
        );
        await t.pump();
      }
      expect(CodeTextStats.inkParagraphsBuilt, 60);
      expect(CodeTextStats.paragraphsBuilt, 0);
    });
  });
}
