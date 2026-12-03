import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/keys.dart';
import '../support/widget/paint.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-SEL', () {
    // B-SEL-1: every box is one row high; a selected break reaches the
    // text area's right edge (B-D8).
    testWidgets('boxes', (t) async {
      final c = testController('first 日本 line\nsecond\nthird line');
      await pumpFocused(t, c);
      final d = c.document;
      c.selection = CodeSelection.single(
        SelectionRange(d.lineStart(0) + 2, d.lineStart(2) + 3),
      );
      await t.pump();
      final boxes = rectsIn(recordPaint(t), testTheme().selection);
      expect(boxes, hasLength(3));
      final right = codeBox(t).geometry!.textArea.right;
      for (final b in boxes) {
        expect(b.height, 17);
      }
      expect(boxes[0].right, right, reason: 'line 0 holds its break');
      expect(boxes[1].right, right, reason: 'line 1 holds its break');
      expect(boxes[2].right, lessThan(right));
    });

    // B-SEL-4: without focus the selection is selectionUnfocused.
    testWidgets('unfocused', (t) async {
      final c = testController('alpha beta\ngamma');
      await pumpCode(t, c);
      c.selection = const CodeSelection.single(SelectionRange(0, 5));
      await t.pump();
      final theme = testTheme();
      var calls = recordPaint(t);
      expect(rectsIn(calls, theme.selection), isEmpty);
      expect(rectsIn(calls, theme.selectionUnfocused), hasLength(1));
      await pumpFocused(t, c);
      calls = recordPaint(t);
      expect(rectsIn(calls, theme.selection), hasLength(1));
    });
  }, skip: 'lane (c)');
}
