import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/layout/line_measurer.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/surface.dart';

/// [line]'s laid-out piece in view.
MeasuredLine _line(WidgetTester t, int line) =>
    codeBox(t).rowsInView.pieces.firstWhere((p) => p.line == line).layout;

void main() {
  group('B-DISP', () {
    // B-DISP-2: tab stops as laid out; copy keeps the real tab.
    testWidgets('tab stops', (t) async {
      for (final size in [2, 4, 8]) {
        final c = testController('\tx\nab\tc\n漢\tx', tabSize: size);
        await pumpCode(t, c, wrap: false);
        final narrow = codeBox(t).metrics!.narrowAdvance;
        final wide = codeBox(t).metrics!.wideAdvance;
        expect(_line(t, 0).display.text, '${' ' * size}x');
        expect(
          _line(t, 0).caretRect(1, CaretBias.downstream).left,
          closeTo(size * narrow, 0.01),
        );
        final ab = _line(t, 1);
        expect(ab.display.text, 'ab${' ' * (size - 2 % size)}c');
        // After a wide character the stop is by cells (O1): 漢 is 2.
        final kanji = _line(t, 2);
        final spaces = size - 2 % size;
        expect(kanji.display.text, '漢${' ' * spaces}x');
        expect(
          kanji.caretRect(2, CaretBias.downstream).left,
          closeTo(wide + spaces * narrow, 0.01),
        );
        c.selectAll();
        expect(c.selectedText, '\tx\nab\tc\n漢\tx');
        await t.pumpWidget(const SizedBox());
      }
    });

    // B-DISP-3: hidden characters never reach the paragraph raw.
    testWidgets('hidden characters', (t) async {
      final c = testController(
        'a\u202Ebcd\u202Cx\n\u{1F468}\u200D\u{1F469}\u200D\u{1F467}\na\u200Bb',
      );
      await pumpCode(t, c);
      final bidi = _line(t, 0).display;
      expect(bidi.text, 'a\u00A0bcd\u00A0x');
      expect(bidi.specials.map((s) => s.kind), [
        SpecialKind.bidi,
        SpecialKind.bidi,
      ]);
      expect(_line(t, 1).display.specials, isEmpty);
      final zero = _line(t, 2).display;
      expect(zero.specials.single.kind, SpecialKind.zeroWidth);
    });

    // B-DISP-4: rows come from wrapping only.
    testWidgets('no hard breaks', (t) async {
      final c = testController('one\u2028two\u2029three');
      await pumpCode(t, c, wrap: false);
      final line = _line(t, 0);
      expect(line.rows, 1);
      expect(line.display.text.contains('\u2028'), isFalse);
      expect(modelOf(c).rows.totalRows, 1);
    });

    // B.2.5, RW12: a long line's later chunk takes its tab stops from the
    // cells before it once the worker's exact cells land, not from the
    // estimate the first layout had.
    testWidgets('later chunks keep their stops', (t) async {
      final c = testController(List.filled(3000, 'a\tbc').join());
      await pumpCode(t, c);
      await settleWork(t);
      final p = codeBox(t).rowsInView.pieces.firstWhere((p) => p.chunk == 1);
      final start = modelOf(c).rows.longLine(0)!.startCellsOf(1);
      final chunk = c.document.lineChunks(0)[1];
      expect(
        p.layout.display.text,
        LineDisplay.of(chunk, tabSize: 4, startCells: start).text,
      );
    });
  });
}
