import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/place.dart' show SettingsSection;
import 'package:nushi/settings.dart';
import 'package:nushi/source_editor.dart';

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'settings_harness.dart';
import 'sumi_edit_helpers.dart';

// The S4 switch (spec C.1.6): off by default, so re_editor edits; read
// when a FileEdit is made, so an open edit keeps its engine, and with it
// its line-ending rule (R6), until its tab closes; null in app.json until
// the switch is pressed.

void main() {
  setUpAll(loadFonts);

  group('the switch', () {
    // Off by default, nothing stored: today's editor.
    testWidgets('off by default', (tester) async {
      expect(newCodeEditor.value, isNull);
      expect(newEditorOn, isFalse);
      final (d, _) = await openEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      expect(find.byType(SourceEditor), findsOneWidget);
      expect(editableCode, findsNothing);
      await endEditor(tester, d);
      expect(readSaved().containsKey('newCodeEditor'), isFalse);
    }, variant: onMac);

    // On: files opened after it edit in the new editor; an edit open
    // before keeps re_editor until its tab closes.
    testWidgets('on applies to files opened after', (tester) async {
      final (d, _) = await openEditor(tester, {
        'main.go': utf8.encode(goSource),
        'b.go': utf8.encode('package b\n'),
      });
      expect(find.byType(SourceEditor), findsOneWidget);
      newCodeEditor.value = true;
      await tester.pumpAndSettle();
      expect(find.byType(SourceEditor), findsOneWidget, reason: 'kept');
      chatC(d).openInFiles('b.go');
      await tester.pumpAndSettle();
      expect(editableCode, findsOneWidget);
      expect(sumiController(tester).document.text, 'package b\n');
      await endEditor(tester, d);
    }, variant: onMac);

    // An open edit keeps its engine's ending rule: a mixed-ending change
    // on disk turns an old-engine edit read-only and merges into a
    // new-engine one.
    testWidgets('an open edit keeps its line endings', (tester) async {
      final (d, fake) = await openEditor(tester, {
        'main.go': utf8.encode('a\nb\n'),
        'b.go': utf8.encode('x\ny\n'),
      });
      newCodeEditor.value = true;
      chatC(d).openInFiles('b.go');
      await tester.pumpAndSettle();
      fake
        ..putFile('main.go', utf8.encode('a\r\nb\n'))
        ..putFile('b.go', utf8.encode('x\r\ny\n'));
      await tester.pumpAndSettle();
      expect(editOf(d).readOnly, 'its lines end both in CRLF and LF.');
      expect(editOf(d, 'b.go').readOnly, isNull);
      expect(sumiController(tester).document.toRawString(), 'x\r\ny\n');
      await endEditor(tester, d);
    }, variant: onMac);

    // Pressed, the switch is stored; its row is in Appearance's Files
    // group.
    testWidgets('stored once pressed', (tester) async {
      final d = await pumpSettingsApp(
        tester,
        settingsFake(),
        SettingsSection.appearance,
      );
      final row = find.text('New code editor');
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Edit files in Nushi’s own editor. Files opened after a change '
          'use it.',
        ),
        findsOneWidget,
      );
      expect(readSaved().containsKey('newCodeEditor'), isFalse);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(newCodeEditor.value, isTrue);
      await tester.pump(const Duration(seconds: 2));
      expect(readSaved()['newCodeEditor'], isTrue);
      await closeView(tester, d);
    }, variant: onMac);
  }, skip: 'lane (d)');
}
