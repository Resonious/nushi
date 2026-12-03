import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/fakes.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-API-11', () {
    // Lists holding the same marks and gutters (new list objects) and a
    // new keys object subscribe, lay out and record nothing.
    testWidgets('equal inputs cost nothing', (t) async {
      final c = testController(codeLines(300));
      final marks = FakeMarks({});
      final column = FakeColumn();
      Future<void> build() => pumpOnSurface(
        t,
        CodeText(
          controller: c,
          theme: testTheme(),
          marks: [marks],
          gutters: [column],
          keys: CodeTextKeys(passThrough: (e) => false),
        ),
      );
      await build();
      final subscribed = (marks.subscribed, column.subscribed);
      final cycles = CodeTextStats.layoutCycles;
      final records = CodeTextStats.contentRecords;
      await build();
      expect((marks.subscribed, column.subscribed), subscribed);
      expect(CodeTextStats.layoutCycles, cycles);
      expect(CodeTextStats.contentRecords, records);
    });
  }, skip: 'lane (d)');
}
