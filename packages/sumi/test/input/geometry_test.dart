import 'package:flutter_test/flutter_test.dart';

import '../support/widget/editing.dart';
import '../support/widget/surface.dart';

// Geometry the client sends every frame while connected (B.9.1): the
// candidate window and the accent popup are placed from it.

void main() {
  group('B-IME-7', () {
    // A scroll of 100 px with no typing: the next frame sends a new caret
    // rect, composing rect and transform (K14: once a frame).
    testWidgets('rects every frame', (t) async {
      final lines = [for (var i = 0; i < 400; i++) 'row $i of the file'];
      await pumpEditable(t, lines.join('\n'), caret: 40);
      List<String> geometry(int from) => [
        for (final m in inputCalls(t, from: from))
          if (m.method == 'TextInput.setCaretRect' ||
              m.method == 'TextInput.setMarkedTextRect' ||
              m.method == 'TextInput.setEditableSizeAndTransform')
            m.method,
      ];
      Map<Object?, Object?> lastOf(String method) =>
          t.testTextInput.log.lastWhere((m) => m.method == method).arguments
              as Map<Object?, Object?>;
      final caretBefore = lastOf('TextInput.setCaretRect');
      final from = t.testTextInput.log.length;
      verticalOf(t).jumpTo(100);
      await t.pump();
      final sent = geometry(from);
      expect(
        sent,
        containsAll([
          'TextInput.setCaretRect',
          'TextInput.setMarkedTextRect',
          'TextInput.setEditableSizeAndTransform',
        ]),
      );
      // Once each a frame.
      expect(sent.where((m) => m == 'TextInput.setCaretRect'), hasLength(1));
      final caretAfter = lastOf('TextInput.setCaretRect');
      expect(caretAfter['y'], (caretBefore['y']! as num) - 100);
    }, variant: macAndLinux);

    // A caret scrolled out of view sends a rect clamped to the viewport.
    testWidgets('a caret out of view is clamped', (t) async {
      final lines = [for (var i = 0; i < 400; i++) 'row $i of the file'];
      await pumpEditable(t, lines.join('\n'), caret: 3);
      verticalOf(t).jumpTo(3000);
      await t.pump();
      final rect =
          t.testTextInput.log
                  .lastWhere((m) => m.method == 'TextInput.setCaretRect')
                  .arguments
              as Map<Object?, Object?>;
      expect(rect['y']! as num, greaterThanOrEqualTo(0));
      expect(
        (rect['y']! as num) + (rect['height']! as num),
        lessThanOrEqualTo(testSurface.height),
      );
    }, variant: macAndLinux);
  }, skip: 'lane (a)');
}
