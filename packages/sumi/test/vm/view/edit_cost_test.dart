import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/fakes.dart';
import '../../support/widget/surface.dart';

/// b at the floor for 300,000 lines, and B ≤ n / 32 (C.5).
const int _b = 14;
const int _blocks = 300000 ~/ 32;

void main() {
  group('K23', () {
    // K23 (S2 part): after Fold all with spans loaded, a line inserted at
    // line 0 1,000 times writes each side table (the indent columns and
    // the span table the scheduler registers) within 3 × 128 + 2b a key,
    // plus 2B on a key that splits or merges a block.
    testWidgets('spans after fold all', (t) async {
      final c = testController(
        codeLines(300000),
        readOnly: false,
        language: 'go',
        syntax: oneSpan,
      );
      await pumpCode(t, c);
      await settleWork(t);
      final model = modelOf(c)..scanFolds();
      await settleWork(t);
      c.foldAll();
      expect(c.highlights.spansAt(0, 0), isNotNull);
      const tables = 2;
      const perKey = tables * (3 * 128 + 2 * _b);
      var splits = 0;
      for (var i = 0; i < 1000; i++) {
        final before = CoreStats.sideTableWrites;
        model.run((s) => insertText(s, 'line $i\n'));
        final wrote = CoreStats.sideTableWrites - before;
        if (wrote > perKey) {
          splits++;
          expect(wrote, lessThanOrEqualTo(perKey + tables * 2 * _blocks));
        }
        c.selection = CodeSelection.caret(0);
      }
      expect(splits, lessThanOrEqualTo(1000 ~/ 32 + 1));
    });
  }, skip: 'lane (e)');
}
