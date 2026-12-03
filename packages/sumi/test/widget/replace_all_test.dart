import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/surface.dart';

void main() {
  group('B-API', () {
    // B-API-4: a re-read keeps the top line and maps selection and folds;
    // a caret inside the replaced lines keeps its line and column.
    testWidgets('re-read', (t) async {
      final lines = codeLines(3000).split('\n');
      final c = testController(lines.join('\n'));
      await pumpCode(t, c);
      c.restore(const CodePlace(topLine: 1000, line: 1500, column: 3));
      await t.pump();
      final top = c.place.topLine;

      // Three lines inserted above the view, line 1,500 changed.
      final next = [
        ...lines.take(10),
        'added one',
        'added two',
        'added three',
        ...lines.sublist(10, 1500),
        'changed line',
        ...lines.sublist(1501),
      ];
      c.replaceAll(next.join('\n'));
      await t.pump();
      expect(c.place.topLine, top + 3);
      expect(c.place.line, 1503);
      expect(c.place.column, 3);
      expect(c.isClean, isTrue);
    });
  }, skip: 'lane (b)');
}
