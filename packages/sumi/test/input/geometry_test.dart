import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/editing.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

// Geometry the client sends every frame while connected (B.9.1): the
// candidate window and the accent popup are placed from it.

void main() {
  group('B-IME-7', () {
    // A scroll of 100 px with no typing: the next frame sends a new caret
    // rect and composing rect, once each (K14: once a frame). The box's
    // size and transform are sent each frame too, and the connection
    // passes them on only when they changed (a scroll moves the text, not
    // the box), so a move of the box itself sends the transform again.
    testWidgets('rects every frame', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final lines = [for (var i = 0; i < 400; i++) 'row $i of the file'];
      final c = testController(lines.join('\n'), readOnly: false);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      Future<void> show(double top) => pumpOnSurface(
        t,
        Padding(
          padding: EdgeInsets.only(top: top),
          child: CodeText(controller: c, theme: testTheme(), focusNode: focus),
        ),
      );
      await show(0);
      focus.requestFocus();
      await t.pump();
      await t.pump();
      caretAt(c, c.document.lineStart(20) + 4);
      await t.pump();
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
      expect(
        inputCalls(t).map((m) => m.method),
        contains('TextInput.setEditableSizeAndTransform'),
      );
      final caretBefore = lastOf('TextInput.setCaretRect');
      var from = t.testTextInput.log.length;
      verticalOf(t).jumpTo(100);
      await t.pump();
      final sent = geometry(from);
      expect(
        sent,
        containsAll(['TextInput.setCaretRect', 'TextInput.setMarkedTextRect']),
      );
      // Once each a frame.
      expect(sent.where((m) => m == 'TextInput.setCaretRect'), hasLength(1));
      final caretAfter = lastOf('TextInput.setCaretRect');
      expect(caretAfter['y'], (caretBefore['y']! as num) - 100);

      from = t.testTextInput.log.length;
      await show(30);
      await t.pump();
      expect(
        geometry(from)
            .where((m) => m == 'TextInput.setEditableSizeAndTransform'),
        hasLength(1),
      );
    }, variant: macAndLinux);

    // A caret scrolled out of view sends a rect clamped to the viewport.
    testWidgets('a caret out of view is clamped', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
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
  });
}
