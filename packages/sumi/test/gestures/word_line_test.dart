import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

const _lines = ['x = fooBar_baz + 1', 'call(foo.bar)', '日本語の文章です', 'コーヒーを飲む'];

void main() {
  group('B-MOUSE', () {
    // B-MOUSE-2: a double click selects the word rule's run (A.10).
    testWidgets('double click', (t) async {
      final c = testController(_lines.join('\n'));
      await pumpCode(t, c);
      final cases = [(0, 6), (1, 6), (1, 10), (2, 1), (3, 1)];
      for (final (line, column) in cases) {
        final offset = c.document.lineStart(line) + column;
        final expected = selectWordAt(
          modelOf(c).state,
          offset,
        )!.selection.primary.range;
        await click(t, globalAt(t, line, column, dx: 1), count: 2);
        expect(c.selection.primary.range, expected, reason: '$line:$column');
      }
    });

    // B-MOUSE-3: a triple click selects the line with its break; a drag
    // after it extends by lines.
    testWidgets('triple click', (t) async {
      final c = testController(_lines.join('\n'));
      await pumpCode(t, c);
      await click(t, globalAt(t, 1, 3), count: 3);
      expect(
        c.selection.primary.range,
        CodeRange(c.document.lineStart(1), c.document.lineStart(2)),
      );
      final g = await t.startGesture(
        globalAt(t, 1, 3),
        kind: PointerDeviceKind.mouse,
      );
      await g.up();
      await t.pump(const Duration(milliseconds: 50));
      await g.down(globalAt(t, 1, 3));
      await t.pump(const Duration(milliseconds: 50));
      await g.up();
      await t.pump(const Duration(milliseconds: 50));
      await g.down(globalAt(t, 1, 3));
      await g.moveTo(globalAt(t, 2, 2));
      await t.pump();
      await g.up();
      await t.pump(const Duration(milliseconds: 500));
      expect(
        c.selection.primary.range,
        CodeRange(c.document.lineStart(1), c.document.lineStart(3)),
      );
    });
  }, skip: 'lane (c)');
}
