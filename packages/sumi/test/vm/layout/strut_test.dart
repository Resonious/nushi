import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import '../../support/widget/surface.dart';
import '../support/fonts.dart';

/// Lines of ASCII, kana and kanji, the CJK test font in the fallback.
const _lines = ['let total = count + 1;', 'かなだけのぎょう', '漢字と仮名の行です'];

void main() {
  group('B-STRUT', () {
    // B-STRUT-1.
    testWidgets('rows are whole', (t) async {
      final fonts = (await t.runAsync(loadTestFonts))!;
      final style = testText.copyWith(fontFamilyFallback: fonts.fallback);
      final c = testController(_lines.join('\n'));
      await pumpCode(t, c, theme: testTheme(text: style));
      final box = codeBox(t);
      final lh = box.metrics!.lineHeight;
      expect(lh, 17);
      final index = modelOf(c).rows;
      for (final p in box.rowsInView.pieces) {
        final boxes = p.layout.boxesFor(0, p.layout.length);
        expect(boxes, isNotEmpty, reason: 'line ${p.line}');
        for (final b in boxes) {
          expect(b.height, lh, reason: 'line ${p.line}');
        }
        expect(boxes.last.bottom / lh, p.rows, reason: 'line ${p.line}');
        expect(index.ownRows(p.line), p.rows, reason: 'line ${p.line}');
      }

      // The control: without height and strut the CJK subset's taller
      // metrics grow the kana and kanji line, so the test sees growth.
      final b =
          ui.ParagraphBuilder(
              ui.ParagraphStyle(textDirection: ui.TextDirection.ltr),
            )
            ..pushStyle(
              ui.TextStyle(
                fontFamily: testFamily,
                fontFamilyFallback: fonts.fallback,
                fontSize: 12,
              ),
            )
            ..addText(_lines[2]);
      final loose = b.build()
        ..layout(const ui.ParagraphConstraints(width: 1e7));
      expect(loose.height, greaterThan(lh));
      loose.dispose();
    });
  }, skip: 'lane (a)');
}
