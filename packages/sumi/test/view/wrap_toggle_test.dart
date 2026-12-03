import 'package:flutter_test/flutter_test.dart';

import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-WRAP', () {
    // B-WRAP-3: toggling wrap keeps the anchor line's first row at its y.
    testWidgets('keeps the top line', (t) async {
      final lines = [
        for (var i = 0; i < 400; i++)
          if (i.isEven)
            'short $i'
          else
            'final long$i = ${List.filled(30, 'value$i').join(' + ')};',
      ];
      final c = testController(lines.join('\n'));
      await pumpCode(t, c);
      verticalOf(t).jumpTo(2000);
      await t.pump();
      final top = c.place.topLine;
      final y = rowY(t, top);
      await pumpCode(t, c, wrap: false);
      expect(c.place.topLine, top);
      expect(rowY(t, top), y);
      await pumpCode(t, c);
      expect(c.place.topLine, top);
      expect(rowY(t, top), y);
    });
  }, skip: 'lane (b)');
}
