import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-MOUSE-5', () {
    // A right click inside the selection keeps it; outside it moves the
    // caret with nothing selected; in the gutter it moves nothing.
    testWidgets('keeps or moves', (t) async {
      final c = testController('first line here\nsecond line here\nthird');
      final taps = <CodeTap>[];
      await pumpCode(t, c, onSecondaryTap: taps.add);
      final start = c.document.lineStart(1);
      final kept = CodeSelection.single(SelectionRange(start, start + 6));
      c.selection = kept;
      await t.pump();

      await click(t, globalAt(t, 1, 3), buttons: kSecondaryMouseButton);
      expect(c.selection, kept);
      expect(taps.last.insideSelection, isTrue);
      expect((taps.last.line, taps.last.column), (1, 3));
      expect(taps.last.inGutter, isFalse);

      await click(t, globalAt(t, 2, 2), buttons: kSecondaryMouseButton);
      expect(c.selection.primary.isEmpty, isTrue);
      expect(c.selection.primary.head, c.document.lineStart(2) + 2);
      expect(taps.last.insideSelection, isFalse);
      expect((taps.last.line, taps.last.column), (2, 2));

      final before = c.selection;
      final box = codeBox(t);
      final number = box.geometry!.gutter.numbers.center.dx;
      await click(
        t,
        box.localToGlobal(Offset(number, pieceOf(t, 0)!.top + 8)),
        buttons: kSecondaryMouseButton,
      );
      expect(c.selection, before);
      expect(taps.last.inGutter, isTrue);
      expect((taps.last.line, taps.last.column), (0, 0));
    });
  }, skip: 'lane (c)');
}
