import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/testing.dart';

import '../support/widget/fakes.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-API-6', () {
    // MarkSource.collect is asked for rows in view only, and on a long
    // unwrapped line only for the columns in sight.
    testWidgets('in sight only', (t) async {
      final c = testController(codeLines(3000));
      final marks = FakeMarks({});
      await pumpCode(t, c, marks: [marks]);
      final first = codeBox(t).rowsInView.firstLine;
      final last = codeBox(t).rowsInView.lastLine;
      expect(marks.asked, isNotEmpty);
      for (final (line, _, _) in marks.asked) {
        expect(line, inInclusiveRange(first, last));
      }
      expect(marks.asked.length, lessThanOrEqualTo(surfaceBudget));

      final long = testController(oneLine(200000));
      final sight = FakeMarks({});
      await pumpCode(t, long, marks: [sight], wrap: false);
      horizontalOf(t).jumpTo(50000);
      await t.pump();
      final columns = testSurface.width / codeBox(t).metrics!.narrowAdvance;
      for (final (_, from, to) in sight.asked) {
        expect(to - from, lessThanOrEqualTo(2 * columns + 2 * 2048));
      }
      expect(sight.asked.any((a) => a.$2 > 0), isTrue);
    });
  }, skip: 'lane (d)');
}
