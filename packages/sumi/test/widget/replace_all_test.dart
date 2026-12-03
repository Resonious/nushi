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
      c.restore(const CodePlace(topLine: 1000, line: 20, column: 3));
      await t.pump();
      final top = c.place.topLine;

      // Three lines inserted at line 10 and line 20 changed: one trimmed
      // splice over lines 10 to 20, above the view. The top line moves
      // with the lines; the caret, inside the replaced lines, keeps its
      // line and column (A.3.3).
      final next = [
        ...lines.take(10),
        'added one',
        'added two',
        'added three',
        ...lines.sublist(10, 20),
        'changed line',
        ...lines.sublist(21),
      ];
      c.replaceAll(next.join('\n'));
      await t.pump();
      expect(c.place.topLine, top + 3);
      expect(c.place.line, 20);
      expect(c.place.column, 3);
    });
  });
}
