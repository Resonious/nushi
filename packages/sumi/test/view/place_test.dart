import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-SCROLL', () {
    // B-SCROLL-11: a place opens with its top line at the top in the
    // first frame.
    testWidgets('opens in place', (t) async {
      final c = testController(
        codeLines(300000),
        place: const CodePlace(topLine: 120000, line: 120010, column: 2),
      );
      await pumpCode(t, c);
      expect(c.place.topLine, 120000);
      expect(rowY(t, 120000), 0);
      expect(c.place.line, 120010);
      expect(c.place.column, 2);
      expect(CodeTextStats.layoutCycles, lessThanOrEqualTo(2));
    });
  }, skip: 'lane (b)');
}
