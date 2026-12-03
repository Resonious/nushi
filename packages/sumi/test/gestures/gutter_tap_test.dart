import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-MOUSE-7', () {
    // A click on a line number selects the line with its break (S2; the
    // chevron and the chip are S3's).
    testWidgets('gutter', (t) async {
      final c = testController('zero\none\ntwo\nthree\nfour\nfive\nsix');
      await pumpCode(t, c);
      final box = codeBox(t);
      final x = box.geometry!.gutter.numbers.center.dx;
      await click(t, box.localToGlobal(Offset(x, pieceOf(t, 5)!.top + 8)));
      expect(
        c.selection.primary.range,
        CodeRange(c.document.lineStart(5), c.document.lineStart(6)),
      );
    });
  }, skip: 'lane (c)');
}
