import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/testing.dart';

import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-API', () {
    // B-API-5: the rows of lines in view, in global coordinates.
    testWidgets('rect of lines', (t) async {
      final c = testController(codeLines(1000));
      await pumpCode(t, c);
      verticalOf(t).jumpTo(17.0 * 100);
      await t.pump();
      final rect = c.globalRectOfLines(110, 112)!;
      final box = codeBox(t);
      final origin = box.localToGlobal(Offset.zero);
      expect(rect.top, origin.dy + rowY(t, 110));
      expect(rect.bottom, origin.dy + rowY(t, 112) + 17);
      expect(rect.left, origin.dx + box.geometry!.textArea.left);
      expect(c.globalRectOfLines(0, 5), isNull, reason: 'scrolled away');
      expect(c.globalRectOfLines(900, 999), isNull);
    });
  }, skip: 'lane (b)');
}
