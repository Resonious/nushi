import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/flutter_ui.dart';

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'sumi_edit_helpers.dart';

// Go to line (spec C-D13, C.1.5): ⌃G (Ctrl+Shift+G on Linux and
// Windows) opens a one-field bar in the find bar's place; it takes `L` or
// `L:C`, Enter goes there, Esc closes it and gives the focus back.

/// [n] numbered lines (invented).
String _lines(int n) =>
    [for (var i = 1; i <= n; i++) 'value_$i := $i\n'].join();

void main() {
  setUpAll(loadFonts);

  group('go to line', () {
    testWidgets('a line, then a line and column', (tester) async {
      final (d, _) = await openSumiEditor(tester, {
        'main.go': utf8.encode(_lines(400)),
      });
      final c = await focusSumi(tester, offset: 0);
      if (defaultTargetPlatform == TargetPlatform.macOS) {
        await press(tester, LogicalKeyboardKey.keyG, ctrl: true);
      } else {
        await press(tester, LogicalKeyboardKey.keyG, ctrl: true, shift: true);
      }
      final field = find.widgetWithText(TextField, 'Go to line');
      expect(field, findsOneWidget);
      await tester.enterText(field, '300');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(c.document.lineAt(c.selection.primary.head), 299);
      expect(c.selection.primary.isEmpty, isTrue);
      expect(field, findsNothing, reason: 'Enter goes and closes');
      expect(c.place.topLine, lessThanOrEqualTo(299));
      expect(c.place.topLine, greaterThan(200));

      await press(tester, LogicalKeyboardKey.keyG, ctrl: true);
      await tester.enterText(find.byType(TextField).last, '12:5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final head = c.selection.primary.head;
      expect(c.document.lineAt(head), 11);
      expect(head - c.document.lineStart(11), 4);
      await endEditor(tester, d);
    }, variant: onMac);

    testWidgets('Esc closes it and the editor has the focus', (tester) async {
      final (d, _) = await openSumiEditor(tester, {
        'main.go': utf8.encode(_lines(50)),
      });
      final c = await focusSumi(tester, offset: 10);
      await press(tester, LogicalKeyboardKey.keyG, ctrl: true);
      expect(find.widgetWithText(TextField, 'Go to line'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.widgetWithText(TextField, 'Go to line'), findsNothing);
      expect(c.selection.primary.head, 10);
      final focused = FocusManager.instance.primaryFocus?.context;
      expect(
        focused != null &&
            find
                .ancestor(
                  of: find.byWidget(focused.widget),
                  matching: editableCode,
                )
                .evaluate()
                .isNotEmpty,
        isTrue,
      );
      await endEditor(tester, d);
    }, variant: onMac);

    testWidgets('Ctrl+Shift+G on Linux', (tester) async {
      final (d, _) = await openSumiEditor(tester, {
        'main.go': utf8.encode(_lines(50)),
      });
      await focusSumi(tester, offset: 0);
      await press(tester, LogicalKeyboardKey.keyG, ctrl: true, shift: true);
      expect(find.widgetWithText(TextField, 'Go to line'), findsOneWidget);
      await endEditor(tester, d);
    }, variant: onLinux);
  }, skip: 'lane (e)');
}
