import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/rewind_picker.dart';
import 'package:nushi/chats/side_chat.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_app.dart';

// A chat's Esc and stop keys as the Vim keys setting has them
// (vim_chat_keys.dart, ADR 0157): off, Esc stops and Esc Esc rewinds as
// before; on, Esc in the box enters Normal mode and Control and C stops
// the turn, copying instead where Control is the command key and there
// is a selection.

/// The message box's field.
Finder get _field => find.descendant(
  of: find.byType(Composer),
  matching: find.byType(TextField),
);

/// [vimApp] with the message box focused, as after a click on it.
Future<(Daemon, FakeDaemon)> _inBox(
  WidgetTester tester, {
  List<Item>? items,
  bool on = true,
  bool busy = false,
}) async {
  final app = await vimApp(tester, items: items, on: on, busy: busy);
  await tester.tap(_field);
  await tester.pump();
  return app;
}

/// Esc twice, as quickly as Esc Esc wants, then the picker's time.
Future<void> _escEsc(WidgetTester tester) async {
  await vimEsc(tester);
  await vimEsc(tester);
  await tester.pumpAndSettle();
}

/// Control and C.
Future<void> _ctrlC(WidgetTester tester) =>
    press(tester, LogicalKeyboardKey.keyC, ctrl: true, settle: false);

void main() {
  setUpAll(loadFonts);

  group('with the setting off nothing changes', () {
    testWidgets('Esc in the box stops the turn', (tester) async {
      final (d, fake) = await _inBox(tester, on: false, busy: true);
      expect(vimBox(tester).hasFocus, isTrue);
      await vimEsc(tester);
      expect(vimStops(fake), 1);
      expect(vimOf(d).mode, VimMode.off);
      await closeView(tester, d);
    }, variant: onMac);

    testWidgets('Esc Esc in the box opens Rewind', (tester) async {
      final (d, _) = await _inBox(tester, on: false);
      await _escEsc(tester);
      expect(find.byType(RewindPicker), findsOne);
      expect(vimOf(d).mode, VimMode.off);
      await closeView(tester, d);
    }, variant: onMac);

    testWidgets('Control and C neither stops nor enters', (tester) async {
      final (d, fake) = await _inBox(tester, on: false, busy: true);
      await _ctrlC(tester);
      expect(vimStops(fake), 0);
      expect(vimOf(d).mode, VimMode.off);
      await closeView(tester, d);
    }, variant: macAndLinux);
  });

  group('with the setting on', () {
    testWidgets('Esc in the box enters Normal mode and never stops the turn; '
        'Esc in Normal stays there', (tester) async {
      final (d, fake) = await _inBox(tester, busy: true);
      expect(vimBox(tester).hasFocus, isTrue);
      await vimEsc(tester);
      final vim = vimOf(d);
      expect(vim.mode, VimMode.normal);
      expect(vim.cursor!.entry, 'a');
      expect(vimBox(tester).hasFocus, isFalse);
      await vimEsc(tester);
      await vimEsc(tester);
      expect(vim.mode, VimMode.normal);
      expect(vim.hint, VimHint.nothing);
      expect(vimStops(fake), 0);
      await closeView(tester, d);
    }, variant: macAndLinux);

    testWidgets('Esc with the completions open only closes them; the next '
        'enters Normal', (tester) async {
      final (d, _) = await _inBox(tester);
      d.chats['c']!.commands = [Command(name: 'compact')];
      await tester.enterText(_field, '/comp');
      await tester.pump();
      expect(find.textContaining('/compact', findRichText: true), findsOne);
      await vimEsc(tester);
      expect(find.textContaining('/compact', findRichText: true), findsNothing);
      expect(vimOf(d).mode, VimMode.off);
      expect(vimBox(tester).hasFocus, isTrue);
      await vimEsc(tester);
      expect(vimOf(d).mode, VimMode.normal);
      expect(d.chats['c']!.draft.text.text, '/comp');
      await closeView(tester, d);
    }, variant: onMac);

    testWidgets('an input method composing in the box keeps its Esc: '
        'nothing enters and nothing stops', (tester) async {
      final (d, fake) = await _inBox(tester, busy: true);
      d.chats['c']!.draft.text.value = const TextEditingValue(
        text: 'かん',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      );
      await tester.pump();
      await vimEsc(tester);
      expect(vimOf(d).mode, VimMode.off);
      expect(vimBox(tester).hasFocus, isTrue);
      expect(vimStops(fake), 0);
      await closeView(tester, d);
    }, variant: onMac);

    testWidgets('Esc Esc never opens Rewind, in the mode or where it '
        "can't start", (tester) async {
      var (d, _) = await _inBox(tester);
      await _escEsc(tester);
      expect(find.byType(RewindPicker), findsNothing);
      expect(vimOf(d).mode, VimMode.normal);
      await closeView(tester, d);

      (d, _) = await _inBox(tester, items: []);
      await _escEsc(tester);
      expect(find.byType(RewindPicker), findsNothing);
      expect(find.text('Nothing to select yet'), findsOne);
      expect(vimBox(tester).hasFocus, isTrue);
      await closeView(tester, d);
    }, variant: onMac);

    testWidgets('Control and C stops the turn from the box and from the '
        'transcript', (tester) async {
      final (d, fake) = await _inBox(tester, busy: true);
      await _ctrlC(tester);
      expect(vimStops(fake), 1);
      // The stop's own wait ended: a second press asks again.
      await tester.pumpAndSettle();
      await vimEsc(tester);
      expect(vimOf(d).mode, VimMode.normal);
      await _ctrlC(tester);
      expect(vimStops(fake), 2);
      expect(vimOf(d).mode, VimMode.normal);
      await closeView(tester, d);
    }, variant: macAndLinux);

    testWidgets('on the Mac Control and C stops even with a mouse selection, '
        'which ⌘C still copies', (tester) async {
      final copies = clipboardCopies(tester);
      final (d, fake) = await _inBox(tester, busy: true);
      await tester.tapAt(
        vimAt(tester, 'first item'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await tester.tapAt(
        vimAt(tester, 'first item'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(vimSelected(tester), isNotEmpty);
      await _ctrlC(tester);
      expect(vimStops(fake), 1);
      expect(copies, isEmpty);
      await press(tester, LogicalKeyboardKey.keyC, cmd: true, settle: false);
      expect(copies, hasLength(1));
      await closeView(tester, d);
    }, variant: onMac);

    testWidgets("Esc in the side chat's box acts on the side chat's own "
        'transcript, not the chat beside it', (tester) async {
      final (d, fake) = await vimApp(tester, fork: true);
      await tester.tap(
        find.textContaining('A second paragraph'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await vimEsc(tester);
      await vimType(tester, 'wves');
      await tester.pumpAndSettle();
      final side = d.chats['c']!.side.value!;
      final box = find.descendant(
        of: find.byType(SideChat),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(box).focusNode.hasFocus, isTrue);
      expect(TranscriptVim.of(side), isNotNull);
      await vimEsc(tester);
      await tester.pump();
      // The side chat's transcript is empty: its mode says so and stays
      // off, and the chat beside it doesn't start.
      expect(find.text('Nothing to select yet'), findsOne);
      expect(TranscriptVim.of(side)!.mode, VimMode.off);
      expect(vimOf(d).mode, VimMode.off);
      expect(vimStops(fake), 0);
      await closeView(tester, d);
    }, variant: onMac);

    group('where Control is the command key', () {
      testWidgets('Control and C copies a Visual selection, and stops the '
          'turn in Normal', (tester) async {
        final copies = clipboardCopies(tester);
        final (d, fake) = await _inBox(tester, busy: true);
        await vimEsc(tester);
        await vimType(tester, 've');
        await _ctrlC(tester);
        expect(copies, ['The']);
        expect(vimStops(fake), 0);
        expect(vimOf(d).mode, VimMode.normal);
        await _ctrlC(tester);
        expect(vimStops(fake), 1);
        expect(copies, ['The']);
        await closeView(tester, d);
      }, variant: onLinux);

      testWidgets('Control and C copies text selected in the box, and '
          'stops the turn with none', (tester) async {
        final copies = clipboardCopies(tester);
        final (d, fake) = await _inBox(tester, busy: true);
        final text = d.chats['c']!.draft.text;
        await tester.enterText(_field, 'warm cache');
        await tester.pump();
        text.selection = const TextSelection(baseOffset: 0, extentOffset: 4);
        await tester.pump();
        await _ctrlC(tester);
        expect(copies, ['warm']);
        expect(vimStops(fake), 0);
        text.selection = const TextSelection.collapsed(offset: 4);
        await tester.pump();
        await _ctrlC(tester);
        expect(vimStops(fake), 1);
        expect(copies, ['warm']);
        await closeView(tester, d);
      }, variant: onLinux);
    });
  });
}
