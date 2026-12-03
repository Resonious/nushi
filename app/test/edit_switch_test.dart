import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/place.dart' show SettingsSection;
import 'package:nushi/settings.dart';
import 'package:nushi/settings_rows.dart' show SettingsPage;
import 'package:nushi/source_editor.dart';

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'settings_harness.dart';
import 'sumi_edit_helpers.dart';

// The S4 switch (spec C.1.6): off by default, so re_editor edits; read
// when a FileEdit is made, so an open edit keeps its engine, and with it
// its line-ending rule (R6), until its tab closes; null in app.json (or
// not there) until the switch is pressed.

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
      // Null until pressed, so a later default reaches it (C.1.6).
      expect(readSaved()['newCodeEditor'], isNull);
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
    // on disk merges into a new-engine edit, and turns an old-engine one
    // read-only (its unsaved text kept). Only the tab showing watches its
    // file, so each change comes while its tab shows.
    testWidgets('an open edit keeps its line endings', (tester) async {
      final (d, fake) = await openEditor(tester, {
        'main.go': utf8.encode('a\nb\n'),
        'b.go': utf8.encode('x\ny\n'),
      });
      newCodeEditor.value = true;
      chatC(d).openInFiles('b.go');
      await tester.pumpAndSettle();
      fake.putFile('b.go', utf8.encode('x\r\ny\n'));
      await tester.pumpAndSettle();
      expect(editOf(d, 'b.go').readOnly, isNull);
      expect(sumiController(tester).document.toRawString(), 'x\r\ny\n');
      chatC(d).openInFiles('main.go');
      await tester.pumpAndSettle();
      expect(find.byType(SourceEditor), findsOneWidget, reason: 'kept');
      await typeIn(tester, editOf(d), '// mine\n');
      fake.putFile('main.go', utf8.encode('a\r\nb\n'));
      await tester.pumpAndSettle();
      expect(editOf(d).readOnly, 'its lines end both in CRLF and LF.');
      expect(editOf(d).text, '// mine\na\nb\n');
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
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find
            .descendant(
              of: find.byType(SettingsPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Edit files in Nushi’s own editor. Files opened after a change '
          'use it.',
        ),
        findsOneWidget,
      );
      expect(readSaved()['newCodeEditor'], isNull);
      await tester.tap(find.byKey(const ValueKey('new-code-editor')));
      await tester.pumpAndSettle();
      expect(newCodeEditor.value, isTrue);
      await tester.pump(const Duration(seconds: 2));
      expect(readSaved()['newCodeEditor'], isTrue);
      await closeView(tester, d);
    }, variant: onMac);
  });
}
