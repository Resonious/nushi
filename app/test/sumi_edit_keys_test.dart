import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SingleActivator;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chat.dart' show ChatTab;
import 'package:nushi/files_pane.dart' show FilesPane;
import 'package:nushi/key_rules.dart' show refusal;
import 'package:nushi/palette.dart' show Palette;
import 'package:nushi/place.dart' show GitHubPlace;

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'ime_helpers.dart';
import 'shown_source.dart' show flushWork;
import 'sumi_edit_helpers.dart';

// The new editor's keys the app owns (spec C.1.5, S4): the comment key
// fires in the editor, the app's own keys reach the app from a focused
// editor, the keys a Mac text field moves with can't be chosen for an
// action, and Esc collapses the Files pane only when nothing composes.

void main() {
  setUpAll(loadFonts);

  group('editor keys', () {
    // ⌘/ toggles a line comment in the editor (the Comment Act).
    testWidgets('⌘/ comments the caret’s line', (tester) async {
      final (d, _) = await openSumiEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      final c = await focusSumi(tester, offset: goSource.indexOf('func'));
      await press(tester, LogicalKeyboardKey.slash, cmd: true);
      expect(c.document.lineText(2), '// func main() {');
      await press(tester, LogicalKeyboardKey.slash, cmd: true);
      expect(c.document.lineText(2), 'func main() {');
      await endEditor(tester, d);
    }, variant: onMac);

    // ⌘S saves from the editor (the editor never binds it, SV1); ⌃Tab
    // reaches the chat's tabs.
    testWidgets('the app’s keys reach the app from the editor', (tester) async {
      final (d, fake) = await openSumiEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      await focusSumi(tester, offset: 0);
      await typeDeltas(tester, '// top\n');
      await press(tester, LogicalKeyboardKey.keyS, cmd: true);
      expect(fake.writes, hasLength(1));
      final tab = chatC(d).tab.value;
      await press(tester, LogicalKeyboardKey.tab, ctrl: true);
      expect(chatC(d).tab.value, isNot(tab));
      expect(chatC(d).tab.value, isA<ChatTab>());
      await endEditor(tester, d);
    }, variant: onMac);

    // ⌘K opens the palette and ⌘G GitHub from the editor; ⌥⌘[ folds in
    // it, as in a read-only file.
    testWidgets('⌘K, ⌘G and ⌥⌘[ from the editor', (tester) async {
      final (d, _) = await openSumiEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      final c = await focusSumi(tester, offset: goSource.indexOf('print'));
      await flushWork(tester); // the fold scan
      await press(tester, LogicalKeyboardKey.bracketLeft, cmd: true, alt: true);
      expect([for (final b in c.folds.blocks) b.header], [2]);
      await press(tester, LogicalKeyboardKey.keyK, cmd: true);
      expect(find.byType(Palette), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(Palette), findsNothing);
      await focusSumi(tester);
      await press(tester, LogicalKeyboardKey.keyG, cmd: true);
      expect(d.place, isA<GitHubPlace>());
      await endEditor(tester, d);
    }, variant: onMac);

    // Esc not composing collapses the expanded Files pane through
    // onEscape (C-D14); while composing it goes to the input method and
    // the pane stays expanded.
    testWidgets('Esc collapses the pane only when nothing composes', (
      tester,
    ) async {
      final (d, _) = await openSumiEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      Finder inFiles(String tooltip) => find.descendant(
        of: find.byType(FilesPane),
        matching: find.byTooltip(tooltip),
      );
      await tester.tap(inFiles('Expand'));
      await tester.pumpAndSettle();
      final c = await focusSumi(tester, offset: 3);
      await compose(tester, 'に');
      await press(tester, LogicalKeyboardKey.escape);
      expect(inFiles('Collapse'), findsOneWidget, reason: 'it stays');
      expect(c.isComposing, isTrue);
      await commit(tester, '日');
      await press(tester, LogicalKeyboardKey.escape);
      expect(inFiles('Expand'), findsOneWidget, reason: 'collapsed');
      expect(editableCode, findsOneWidget, reason: 'beside the chat');
      await endEditor(tester, d);
    }, variant: onMac);

    // Enter confirming a candidate is the input method's: nothing in the
    // app acts on it, and no line break is typed.
    testWidgets('Enter while composing stays with the input method', (
      tester,
    ) async {
      final (d, fake) = await openSumiEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      final c = await focusSumi(tester, offset: 3);
      await compose(tester, 'にほん');
      final lines = c.document.lineCount;
      await press(tester, LogicalKeyboardKey.enter);
      expect(c.document.lineCount, lines);
      expect(c.isComposing, isTrue);
      expect(fake.writes, isEmpty);
      await endEditor(tester, d);
    }, variant: onMac);
  });

  group('key rules', () {
    // A Mac text field's own moves can't be chosen for an action, as the
    // editor now takes them (spec C.1.5): ⌃L, ⇧⌃ letters, ⌃⌥F, ⌃⌥B,
    // ⌥Page Up and Down, ⇧Home, ⇧End, ⇧Page Up and ⇧Page Down.
    testWidgets('the editor’s Mac moves are refused', (tester) async {
      for (final key in const [
        SingleActivator(LogicalKeyboardKey.keyL, control: true),
        SingleActivator(LogicalKeyboardKey.keyA, control: true, shift: true),
        SingleActivator(LogicalKeyboardKey.keyF, control: true, alt: true),
        SingleActivator(LogicalKeyboardKey.keyB, control: true, alt: true),
        SingleActivator(LogicalKeyboardKey.pageUp, alt: true),
        SingleActivator(LogicalKeyboardKey.pageDown, alt: true),
        SingleActivator(LogicalKeyboardKey.home, shift: true),
        SingleActivator(LogicalKeyboardKey.end, shift: true),
        SingleActivator(LogicalKeyboardKey.pageUp, shift: true),
        SingleActivator(LogicalKeyboardKey.pageDown, shift: true),
      ]) {
        expect(refusal(key), isNotNull, reason: '$key');
      }
    }, variant: onMac);

    // The editor's own keys with no letter, as a Mac's text fields have
    // them: ⌥⇥ types a tab and ⌘. is Esc. The editor passes a chosen key
    // on to the app before its own, so it would lose them.
    testWidgets('the editor’s ⌥⇥ and ⌘. are refused', (tester) async {
      for (final key in const [
        SingleActivator(LogicalKeyboardKey.tab, alt: true),
        SingleActivator(LogicalKeyboardKey.period, meta: true),
      ]) {
        expect(refusal(key), 'A text field keeps it', reason: '$key');
      }
    }, variant: onMac);
  });
}
