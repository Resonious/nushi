import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/jump_chip.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_app.dart';

// The transcript's Vim keys (the vimKeys setting): keys through the
// transcript's focus, the mode and who owns the focus. Each sends real
// key events with their characters.

/// The app with the mode entered: a click in the transcript, then Esc.
Future<(Daemon, FakeDaemon, TranscriptVim)> _normal(
  WidgetTester tester, {
  bool busy = false,
  Size size = const Size(1400, 900),
}) async {
  final (d, fake) = await vimApp(tester, busy: busy, size: size);
  await tester.tap(
    find.textContaining('A second paragraph'),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await vimEsc(tester);
  final vim = vimOf(d);
  expect(vim.mode, VimMode.normal);
  return (d, fake, vim);
}

/// The text under the cursor, on to its entry's end.
String _at(WidgetTester tester, TranscriptVim vim) =>
    vimFrom(tester, vim.cursor!);

/// A drag from [from] to [to], as a mouse makes it.
Future<void> _drag(WidgetTester tester, Offset from, Offset to) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: from);
  await mouse.down(from);
  await tester.pump();
  await mouse.moveTo(Offset.lerp(from, to, .5)!);
  await tester.pump();
  await mouse.moveTo(to);
  await tester.pump();
  await mouse.up();
  await tester.pump();
  await mouse.removePointer();
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadFonts);

  testWidgets('flow (a): Esc in the transcript puts the cursor on the '
      "newest message's first character; v and five e select the sentence", (
    tester,
  ) async {
    final (d, _, vim) = await _normal(tester);
    expect(vim.cursor!.entry, 'a');
    expect(_at(tester, vim), startsWith('The cache'));

    await vimType(tester, 'v');
    expect(vim.mode, VimMode.visual);
    expect(vimSelected(tester), 'T');
    await vimType(tester, 'eeeee');
    expect(vimSelected(tester), 'The cache is warm.');
    // Keys select without the mouse's toolbar.
    expect(find.byType(SelectionToolbar), findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('flow (b): j down to a code line, V selects the whole line, '
      'Esc goes back to Normal with nothing selected', (tester) async {
    final (d, _, vim) = await _normal(tester);
    for (var i = 0; i < 8 && !_at(tester, vim).startsWith('retries'); i++) {
      await vimType(tester, 'j');
    }
    expect(_at(tester, vim), startsWith('retries = 3'));
    await vimType(tester, 'llV');
    expect(vim.mode, VimMode.visualLine);
    expect(vimSelected(tester), 'retries = 3');
    await vimEsc(tester);
    expect(vim.mode, VimMode.normal);
    expect(vimSelected(tester), '');
    expect(_at(tester, vim), startsWith('tries = 3'));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets(r'w, $, 0, }, {, G and gg move the cursor through the '
      'transcript', (tester) async {
    final (d, _, vim) = await _normal(tester);
    await vimType(tester, 'w');
    expect(_at(tester, vim), startsWith('cache is'));
    await vimType(tester, r'$');
    expect(_at(tester, vim), startsWith('.\nA second'));
    await vimType(tester, '0');
    expect(_at(tester, vim), startsWith('The cache'));
    await vimType(tester, '}');
    expect(_at(tester, vim), startsWith('.\nA second'));
    await vimType(tester, '{');
    expect(_at(tester, vim), startsWith('The cache'));
    await vimType(tester, 'G');
    expect(_at(tester, vim), '9');
    await vimType(tester, 'gg');
    expect(
      (vim.cursor!.entry, _at(tester, vim)),
      ('u', 'How warm is the cache?'),
    );
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('text objects and o: viw, o then l, vip', (tester) async {
    final (d, _, vim) = await _normal(tester);
    await vimType(tester, 'wviw');
    expect(vimSelected(tester), 'cache');
    await vimType(tester, 'ol');
    expect(vimSelected(tester), 'ache');
    await vimType(tester, 'vvaw');
    expect(vimSelected(tester), 'cache ');
    await vimType(tester, 'vvip');
    expect(vimSelected(tester), 'The cache is warm. Tests pass.');
    await vimType(tester, 'v');
    expect(vim.mode, VimMode.normal);
    expect(vimSelected(tester), '');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a key with no meaning and Esc in Normal flash a hint and '
      'type nothing; a digit starts a count, which Esc lets go; Esc never '
      'stops the turn', (tester) async {
    final (d, fake, vim) = await _normal(tester, busy: true);
    final was = vim.cursor;
    await vimType(tester, 'x');
    expect(vim.hint, VimHint.nothing);
    await tester.pump(const Duration(seconds: 2));
    await vimType(tester, '3');
    expect((vim.hint, vim.pending), (null, '3'));
    await vimEsc(tester);
    expect((vim.hint, vim.pending), (null, ''));
    await vimEsc(tester);
    expect(vim.hint, VimHint.nothing);
    expect(vim.mode, VimMode.normal);
    expect(vim.cursor, was);
    expect(vimStops(fake), 0);
    expect(d.chats['c']!.draft.text.text, '');
    await tester.pump(const Duration(seconds: 2));
    expect(vim.hint, isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a count started while a question waits for its answer '
      'says to click the question; once it is answered, a count is only '
      'a count', (tester) async {
    Item question(String status) => Item(
      id: 'q',
      kind: ItemKind.ITEM_KIND_QUESTION,
      status: status,
      text: 'Which format?',
      fields: [
        Field(
          id: 'f',
          title: 'Format',
          type: FieldType.FIELD_TYPE_CHOICE,
          options: [
            Option(id: 'csv', name: 'CSV'),
            Option(id: 'tsv', name: 'TSV'),
          ],
          values: status == 'pending' ? const [] : ['csv'],
        ),
      ],
    );
    for (final (status, hint) in [
      ('pending', VimHint.question),
      ('answered', null),
    ]) {
      final (d, _) = await vimApp(
        tester,
        items: [...vimItems, question(status)],
        waiting: status == 'pending',
      );
      await tester.tap(
        find.textContaining('A second paragraph'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await vimEsc(tester);
      final vim = vimOf(d);
      expect(vim.mode, VimMode.normal);
      await vimType(tester, '2');
      expect((vim.hint, vim.pending), (hint, '2'), reason: status);
      // Beside the pending count in the pill.
      expect(
        find.text('Click the question to answer').evaluate().length,
        hint == null ? 0 : 1,
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('vim pending'))).data,
        '2',
      );
      await vimType(tester, 'j');
      expect((vim.pending, vim.mode), ('', VimMode.normal));
      await closeView(tester, d);
    }
  }, variant: onMac);

  testWidgets('Shift, Control, Option and ⌘ pressed alone flash nothing: '
      'V after Shift starts Visual line with no hint', (tester) async {
    final (d, _, vim) = await _normal(tester);
    for (final k in [
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.metaLeft,
    ]) {
      await tester.sendKeyEvent(k);
      await tester.pump();
      expect(vim.hint, isNull, reason: '$k');
    }
    await vimType(tester, 'V');
    expect(vim.mode, VimMode.visualLine);
    expect(vim.hint, isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Shift+arrows and ⌘A change nothing; a held j repeats; ⌥8 '
      'types { on a German layout and Shift 0 is 0 on AZERTY', (tester) async {
    final (d, _, vim) = await _normal(tester);
    final was = vim.cursor;
    await press(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await press(tester, LogicalKeyboardKey.keyA, cmd: true);
    expect(vim.cursor, was);
    expect(vimSelected(tester), '');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyJ, character: 'j');
    await tester.pump();
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyJ, character: 'j');
      await tester.pump();
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ);
    await tester.pump();
    // Three lines down at the first column: the second item's marker.
    expect(_at(tester, vim), startsWith('•\nsecond item'));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit8, character: '{');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(_at(tester, vim), startsWith('•\nfirst item'));
    await vimType(tester, 'w');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0, character: '0');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_at(tester, vim), startsWith('first item'));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Control+D and Control+U move the cursor on Linux too, where '
      'Control is the command key', (tester) async {
    final (d, _, vim) = await _normal(tester);
    final was = vim.cursor!;
    await press(tester, LogicalKeyboardKey.keyD, ctrl: true);
    final down = vim.cursor!;
    expect(down.offset, greaterThan(was.offset));
    expect(d.chats['c']!.pinnedMessages, isEmpty);
    await press(tester, LogicalKeyboardKey.keyU, ctrl: true);
    expect(vim.cursor!.offset, lessThan(down.offset));
    expect(vim.mode, VimMode.normal);
    await closeView(tester, d);
  }, variant: macAndLinux);

  for (final key in ['i', 'a', 'A', 'I']) {
    testWidgets('$key leaves to the box, the draft and its caret as they '
        'were', (tester) async {
      final (d, _) = await vimApp(tester);
      final draft = d.chats['c']!.draft.text
        ..text = 'warm cache'
        ..selection = const TextSelection.collapsed(offset: 4);
      await tester.pump();
      await tester.tap(
        find.textContaining('A second paragraph'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await vimEsc(tester);
      final vim = vimOf(d);
      expect(vim.mode, VimMode.normal);
      await vimType(tester, key);
      await tester.pump();
      expect(vim.mode, VimMode.off);
      expect(vimBox(tester).hasFocus, isTrue);
      expect(draft.text, 'warm cache');
      expect(draft.selection, const TextSelection.collapsed(offset: 4));
      await closeView(tester, d);
    }, variant: onMac);
  }

  testWidgets('a click on the box ends the mode; the app going to the '
      'background and back keeps it', (tester) async {
    final (d, _, vim) = await _normal(tester);
    await vimType(tester, 've');
    final binding = tester.binding;
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(s);
      await tester.pump();
    }
    expect(vim.mode, VimMode.visual);

    await tester.tap(
      find.descendant(
        of: find.byType(Composer),
        matching: find.byType(EditableText),
      ),
    );
    await tester.pump();
    expect(vim.mode, VimMode.off);
    expect(vimBox(tester).hasFocus, isTrue);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Jump to latest leaves the mode and follows the stream', (
    tester,
  ) async {
    final (d, _, vim) = await _normal(tester);
    expect(find.byType(JumpChip), findsOne); // entering held the view
    await tester.tap(find.byType(JumpChip));
    await tester.pumpAndSettle();
    expect(vim.mode, VimMode.off);
    expect(find.byType(JumpChip), findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a narrow window takes the same keys', (tester) async {
    final (d, _, vim) = await _normal(tester, size: const Size(720, 900));
    await vimType(tester, 'wve');
    expect(vimSelected(tester), 'cache');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Esc with a mouse selection up enters Normal: the selection '
      'and its toolbar go', (tester) async {
    final (d, _) = await vimApp(tester);
    await _drag(
      tester,
      vimAt(tester, 'first item'),
      vimAt(tester, 'first item', end: true),
    );
    expect(find.byType(SelectionToolbar), findsOne);
    await vimEsc(tester);
    expect(vimOf(d).mode, VimMode.normal);
    expect(vimSelected(tester), '');
    expect(find.byType(SelectionToolbar), findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('an empty transcript says so and enters nothing; the setting '
      'turned off leaves the mode', (tester) async {
    var (d, _) = await vimApp(tester, items: []);
    expect(vimOf(d).enter(), isFalse);
    await tester.pump();
    expect(vimOf(d).mode, VimMode.off);
    expect(find.text('Nothing to select yet'), findsOne);
    await closeView(tester, d);

    final TranscriptVim vim;
    (d, _, vim) = await _normal(tester);
    await vimType(tester, 've');
    vimKeys.value = false;
    await tester.pump();
    expect(vim.mode, VimMode.off);
    expect(vimSelected(tester), '');
    await closeView(tester, d);
  }, variant: onMac);

  group('with the setting off nothing changes', () {
    testWidgets('Esc in the transcript stops the turn and enters nothing', (
      tester,
    ) async {
      final (d, fake) = await vimApp(tester, on: false, busy: true);
      await tester.tap(
        find.textContaining('A second paragraph'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await vimEsc(tester);
      expect(vimStops(fake), 1);
      expect(vimOf(d).mode, VimMode.off);
      await closeView(tester, d);
    }, variant: onMac);

    testWidgets('a letter typed in the transcript goes to the box', (
      tester,
    ) async {
      final (d, _) = await vimApp(tester, on: false);
      await tester.tap(
        find.textContaining('A second paragraph'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await vimType(tester, 'v');
      expect(d.chats['c']!.draft.text.text, 'v');
      expect(vimBox(tester).hasFocus, isTrue);
      await closeView(tester, d);
    }, variant: onMac);

    for (final on in [false, true]) {
      testWidgets('R on a mouse selection opens the Reply box, ⌘C copies it '
          'with its lines (the setting ${on ? 'on, not entered' : 'off'})', (
        tester,
      ) async {
        final copies = clipboardCopies(tester);
        final (d, _) = await vimApp(tester, on: on);
        await _drag(
          tester,
          vimAt(tester, 'first item'),
          vimAt(tester, 'second', end: true),
        );
        await press(tester, LogicalKeyboardKey.keyC, cmd: true);
        expect(copies, ['first item\n\n• second']);
        await vimType(tester, 'r');
        expect(find.byType(ReplyBox), findsOne);
        expect(vimOf(d).mode, VimMode.off);
        await closeView(tester, d);
      }, variant: onMac);
    }
  });
}
