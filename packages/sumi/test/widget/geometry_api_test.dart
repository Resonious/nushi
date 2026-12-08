import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart' show CodeSelection, SelectionRange;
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

    // The selection's part in view, for a host's actions over it.
    testWidgets('rect of the selection', (t) async {
      final c = testController(codeLines(1000));
      await pumpCode(t, c);
      expect(c.globalRectOfSelection(), isNull, reason: 'nothing selected');
      final doc = c.document;
      c.selection = CodeSelection.single(
        SelectionRange(doc.lineStart(2) + 1, doc.lineStart(4) + 2),
      );
      await t.pump();
      final rect = c.globalRectOfSelection()!;
      final box = codeBox(t);
      final origin = box.localToGlobal(Offset.zero);
      expect(rect.top, origin.dy + rowY(t, 2));
      expect(rect.bottom, origin.dy + rowY(t, 4) + 17);
      expect(rect.left, greaterThanOrEqualTo(origin.dx));
      verticalOf(t).jumpTo(17.0 * 100);
      await t.pump();
      expect(c.globalRectOfSelection(), isNull, reason: 'scrolled away');
    });
  });
}
