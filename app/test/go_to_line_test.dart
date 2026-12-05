import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/go_to_line.dart' show parsePlace;
import 'package:nushi/editor/sumi_view.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/native/conventions.dart' show linuxConventions;
import 'package:nushi/native/native.dart' show native;
import 'package:nushi/native/window_drag_linux.dart' show LinuxWindow;
import 'package:nushi/settings/settings.dart' show newCodeEditor;
import 'package:sumi/sumi.dart';

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';

// Go to line (spec C.1.3, C.1.5): ⌃G (Ctrl+Shift+G on Linux and
// Windows) opens a small dialog with one field; it takes `L` or `L:C`,
// Enter goes there, Esc closes it and gives the focus back.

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

    // While an input method composes in the field, Enter, Esc, Tab and
    // the arrows are its own: none reaches the dialog or the app (the
    // composing guard, composing.dart), so the dialog stays open.
    testWidgets('keys stay with a composing input method', (tester) async {
      // Its window and conventions, as a real Linux machine has. Linux,
      // where a key the framework leaves goes to the input method as is:
      // flutter_test's Mac handler turns Esc into cancelOperation: and Tab
      // into insertTab:, which no input method sends while it composes.
      native
        ..window = const LinuxWindow()
        ..conventions = linuxConventions;
      final (d, _) = await openSumiEditor(tester, {
        'main.go': utf8.encode(_lines(50)),
      });
      final c = await focusSumi(tester, offset: 10);
      await press(tester, LogicalKeyboardKey.keyG, ctrl: true, shift: true);
      await tester.pumpAndSettle();
      final field = find.widgetWithText(TextField, 'Go to line');
      expect(field, findsOneWidget);
      await tester.showKeyboard(field);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '１',
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange(start: 0, end: 1),
        ),
      );
      await tester.pump();
      final text = tester.widget<TextField>(field).controller!;
      expect(text.value.composing, const TextRange(start: 0, end: 1));
      for (final key in [
        LogicalKeyboardKey.escape,
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.tab,
        LogicalKeyboardKey.arrowDown,
      ]) {
        expect(await simulateKeyDownEvent(key), isFalse, reason: '$key');
        await simulateKeyUpEvent(key);
        await tester.pump();
        expect(field, findsOneWidget, reason: '$key');
        expect(text.value.composing.isCollapsed, isFalse, reason: '$key');
      }
      expect(c.selection.primary.head, 10);
      await endEditor(tester, d);
    }, variant: onLinux);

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
      // Its window and conventions, as a real Linux machine has.
      native
        ..window = const LinuxWindow()
        ..conventions = linuxConventions;
      final (d, _) = await openSumiEditor(tester, {
        'main.go': utf8.encode(_lines(50)),
      });
      await focusSumi(tester, offset: 0);
      await press(tester, LogicalKeyboardKey.keyG, ctrl: true, shift: true);
      expect(find.widgetWithText(TextField, 'Go to line'), findsOneWidget);
      await endEditor(tester, d);
    }, variant: onLinux);
  });

  // `L` and `L:C` from 1, as places from 0; the line clamped to the
  // text's, full-width digits as a Japanese input method types them.
  test('a place typed', () {
    expect(parsePlace('300', 400), (299, 0));
    expect(parsePlace(' 12:5 ', 400), (11, 4));
    expect(parsePlace('900', 400), (399, 0));
    expect(parsePlace('0', 400), (0, 0));
    expect(parsePlace('１２：５', 400), (11, 4));
    for (final wrong in ['', 'x', '12:', ':5', '1.5', '-3', '12:5:1']) {
      expect(parsePlace(wrong, 400), isNull, reason: wrong);
    }
  });

  group('go to line in a read-only file', () {
    /// A focused read-only code view of 200 numbered lines, the new
    /// editor switched [on].
    Future<CodeTextController> focused(
      WidgetTester tester, {
      bool on = true,
    }) async {
      newCodeEditor.value = on;
      await tester.pumpWidget(
        themed(
          SizedBox(
            width: 600,
            height: 300,
            child: CodeTextView(_lines(200), path: 'main.go'),
          ),
        ),
      );
      final view = find.byType(CodeText);
      tester
          .widget<Focus>(
            find.descendant(of: view, matching: find.byType(Focus)).first,
          )
          .focusNode!
          .requestFocus();
      await tester.pump();
      return tester.widget<CodeText>(view).controller;
    }

    // With the new editor switched on, ⌃G in a read-only file asks too;
    // a wrong place says so and stays, Go goes.
    testWidgets('a wrong place says so, then Go goes', (tester) async {
      final c = await focused(tester);
      await press(tester, LogicalKeyboardKey.keyG, ctrl: true);
      final field = find.widgetWithText(TextField, 'Go to line');
      await tester.enterText(field, 'line nine');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(field, findsOneWidget, reason: 'a wrong place stays');
      expect(find.textContaining('Type a line number'), findsOneWidget);
      await tester.enterText(field, '150');
      await tester.pump();
      expect(find.textContaining('Type a line number'), findsNothing);
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(c.document.lineAt(c.selection.primary.head), 149);
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<CodeText>(),
        isNotNull,
        reason: 'the view has the focus back',
      );
    }, variant: onMac);

    // On Linux Ctrl+Shift+G asks; Ctrl+G is GitHub's and passes on.
    testWidgets('Ctrl+Shift+G asks on Linux', (tester) async {
      native.conventions = linuxConventions;
      final c = await focused(tester);
      await press(tester, LogicalKeyboardKey.keyG, ctrl: true);
      expect(find.widgetWithText(TextField, 'Go to line'), findsNothing);
      await press(tester, LogicalKeyboardKey.keyG, ctrl: true, shift: true);
      await tester.enterText(
        find.widgetWithText(TextField, 'Go to line'),
        '40:3',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final head = c.selection.primary.head;
      expect(c.document.lineAt(head), 39);
      expect(head - c.document.lineStart(39), 2);
    }, variant: onLinux);

    // Off (as by default), the read-only view leaves ⌃G alone.
    testWidgets('not while the new editor is off', (tester) async {
      await focused(tester, on: false);
      await press(tester, LogicalKeyboardKey.keyG, ctrl: true);
      expect(find.widgetWithText(TextField, 'Go to line'), findsNothing);
    }, variant: onMac);
  });
}
