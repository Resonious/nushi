import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/app_log.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/copy_selection.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_app.dart';

// Visual mode's acts in the transcript's Vim keys: y and ⌘C copy, r
// replies, s asks a side chat; each shows its effect, and the app's log
// gets what was done in counts only.

/// The app with the mode entered (a click in the transcript, then Esc)
/// and [keys] typed.
Future<(Daemon, FakeDaemon, TranscriptVim)> _typed(
  WidgetTester tester,
  String keys, {
  bool fork = false,
}) async {
  final (d, fake) = await vimApp(tester, fork: fork);
  await tester.tap(
    find.textContaining('A second paragraph'),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await vimEsc(tester);
  await vimType(tester, keys);
  return (d, fake, vimOf(d));
}

/// The focus of the text field inside [of].
FocusNode _field(WidgetTester tester, Type of) => tester
    .widget<EditableText>(
      find.descendant(of: find.byType(of), matching: find.byType(EditableText)),
    )
    .focusNode;

/// [code] then a frame.
Future<void> _key(WidgetTester tester, LogicalKeyboardKey code) async {
  await tester.sendKeyEvent(code);
  await tester.pump();
}

void main() {
  setUpAll(loadFonts);

  testWidgets('y copies the selection with its lines, says Copied and goes '
      "back to Normal at the selection's start", (tester) async {
    final copies = clipboardCopies(tester);
    final (d, _, vim) = await _typed(tester, 'veeeee');
    await vimType(tester, 'y');
    expect(copies, ['The cache is warm.']);
    expect(find.text('Copied'), findsOne);
    expect(vim.mode, VimMode.normal);
    expect(vimSelected(tester), '');
    expect(vimFrom(tester, vim.cursor!), startsWith('The cache'));

    // Selected backwards, the cursor goes to the start all the same.
    await vimType(tester, r'$vbby');
    expect(copies.last, 'Tests pass.');
    expect(vimFrom(tester, vim.cursor!), startsWith('Tests pass.'));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('⌘C (Ctrl+C on Linux) copies in Visual mode as y does; in '
      'Normal it copies nothing', (tester) async {
    final copies = clipboardCopies(tester);
    final (d, _, vim) = await _typed(tester, 'jjwV');
    expect(vimSelected(tester), 'first item');
    await press(tester, LogicalKeyboardKey.keyC, cmd: true, settle: false);
    expect(copies, ['first item']);
    expect(find.text('Copied'), findsOne);
    expect(vim.mode, VimMode.normal);
    await press(tester, LogicalKeyboardKey.keyC, cmd: true, settle: false);
    expect(copies, hasLength(1));
    expect(vim.mode, VimMode.normal);
    await closeView(tester, d);
  }, variant: macAndLinux);

  testWidgets("y and ⌘C copy in the setting's form, ⇧⌘C (Ctrl+Shift+C on "
      'Linux) in the other; in Normal ⇧⌘C copies nothing', (tester) async {
    final copies = clipboardCopies(tester);
    final (d, _, vim) = await _typed(tester, 'jjwVj');
    await press(
      tester,
      LogicalKeyboardKey.keyC,
      cmd: true,
      shift: true,
      settle: false,
    );
    expect(copies, ['first item\n\n• second item']);
    expect(vim.mode, VimMode.normal);
    await press(
      tester,
      LogicalKeyboardKey.keyC,
      cmd: true,
      shift: true,
      settle: false,
    );
    expect(copies, hasLength(1));
    await vimType(tester, 'Vjy');
    expect(copies.last, '- first item\n- second item');

    copySelectionAs.value = CopyForm.shown;
    await vimType(tester, 'Vjy');
    expect(copies.last, 'first item\n\n• second item');
    await vimType(tester, 'Vj');
    await press(
      tester,
      LogicalKeyboardKey.keyC,
      cmd: true,
      shift: true,
      settle: false,
    );
    expect(copies.last, '- first item\n- second item');
    await closeView(tester, d);
  }, variant: macAndLinux);

  testWidgets('r opens the Reply box on the selection with its field '
      'focused; a reply typed and sent joins the box and ends the mode', (
    tester,
  ) async {
    final (d, _, vim) = await _typed(tester, 'veeeee');
    await vimType(tester, 'r');
    expect(
      tester.widget<ReplyBox>(find.byType(ReplyBox)).quote,
      'The cache '
      'is warm.',
    );
    expect(_field(tester, ReplyBox).hasFocus, isTrue);
    expect(vim.mode, VimMode.visual); // the selection stays quoted
    expect(vimSelected(tester), 'The cache is warm.');

    await tester.enterText(
      find.descendant(
        of: find.byType(ReplyBox),
        matching: find.byType(EditableText),
      ),
      'Why warm?',
    );
    await _key(tester, LogicalKeyboardKey.enter);
    await tester.pump();
    final reply = d.chats['c']!.draft.replies.value.single;
    expect((reply.quote, reply.text), ('The cache is warm.', 'Why warm?'));
    expect(find.byType(ReplyBox), findsNothing);
    expect(vim.mode, VimMode.off);
    expect(_field(tester, Composer).hasFocus, isTrue);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Esc in the Reply box goes back to Normal with the '
      "transcript's focus, the cursor where it was", (tester) async {
    final (d, _, vim) = await _typed(tester, 'wve');
    final was = vim.cursor;
    await vimType(tester, 'r');
    expect(find.byType(ReplyBox), findsOne);
    await _key(tester, LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(ReplyBox), findsNothing);
    expect(vim.mode, VimMode.normal);
    expect(vim.cursor, was);
    expect(vimSelected(tester), '');
    expect(d.chats['c']!.draft.replies.value, isEmpty);
    // The keys reach the mode again.
    await vimType(tester, 'l');
    expect(vimFrom(tester, vim.cursor!), startsWith(' is warm'));
    expect(vim.mode, VimMode.normal);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('with the Reply box open, a click on the message box ends '
      'the mode, the Reply box staying', (tester) async {
    final (d, _, vim) = await _typed(tester, 'veeeee');
    await vimType(tester, 'r');
    expect(_field(tester, ReplyBox).hasFocus, isTrue);
    expect(vim.mode, VimMode.visual);
    await tester.tap(
      find.descendant(
        of: find.byType(Composer),
        matching: find.byType(EditableText),
      ),
    );
    await tester.pump();
    expect(_field(tester, Composer).hasFocus, isTrue);
    expect(vim.mode, VimMode.off);
    expect(vimSelected(tester), '');
    expect(find.byType(ReplyBox), findsOne);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('s opens the side chat with the selection quoted and ends the '
      'mode', (tester) async {
    final (d, fake, vim) = await _typed(tester, 'wve', fork: true);
    await vimType(tester, 's');
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<ForkChatRequest>(), hasLength(1));
    final side = d.chats['c']!.side.value;
    expect(side?.draft.text.text, '> cache\n\n'); // quoted in its box
    expect(vim.mode, VimMode.off);
    expect(vimSelected(tester), '');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('r and s take the selection as Markdown, whatever the '
      'setting', (tester) async {
    copySelectionAs.value = CopyForm.shown;
    final (d, _, _) = await _typed(tester, 'jjwVj', fork: true);
    await vimType(tester, 'r');
    expect(
      tester.widget<ReplyBox>(find.byType(ReplyBox)).quote,
      '- first item\n- second item',
    );
    await closeView(tester, d);

    final (side, _, _) = await _typed(tester, 'jjwVj', fork: true);
    await vimType(tester, 's');
    await tester.pumpAndSettle();
    expect(
      side.chats['c']!.side.value?.draft.text.text,
      '> - first item\n> - second item\n\n',
    );
    await closeView(tester, side);
  }, variant: onMac);

  testWidgets('s where the chat has no side chat says so and changes '
      'nothing else', (tester) async {
    final (d, fake, vim) = await _typed(tester, 'wve');
    await vimType(tester, 's');
    expect(find.text('No side chat for this chat'), findsOne);
    expect(fake.calls.whereType<ForkChatRequest>(), isEmpty);
    expect(vim.mode, VimMode.visual);
    expect(vimSelected(tester), 'cache');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('r and s in Normal mode flash the pill and do nothing; y '
      'waits for yy, and Esc lets it go', (tester) async {
    final copies = clipboardCopies(tester);
    final (d, fake, vim) = await _typed(tester, '', fork: true);
    for (final k in ['r', 's']) {
      await vimType(tester, k);
      expect(vim.hint, VimHint.nothing);
    }
    await tester.pump(const Duration(seconds: 2));
    await vimType(tester, 'y');
    expect((vim.pending, vim.hint), ('y', null));
    await vimEsc(tester);
    expect((vim.pending, vim.hint), ('', null));
    expect(copies, isEmpty);
    expect(find.byType(ReplyBox), findsNothing);
    expect(fake.calls.whereType<ForkChatRequest>(), isEmpty);
    expect(vim.mode, VimMode.normal);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("the app's log has the mode coming and going and each act, "
      'in counts, never the text', (tester) async {
    final dir = tempDir('vim-log-');
    vimLogTo = AppLog('${dir.path}/app.log');
    addTearDown(() => vimLogTo = null);
    clipboardCopies(tester);
    final (d, _, _) = await _typed(tester, 'veeeeey');
    await vimType(tester, 'i');
    final lines = File('${dir.path}/app.log').readAsLinesSync();
    expect(lines, hasLength(3));
    expect(lines[0], contains('msg="transcript Vim keys on"'));
    expect(
      lines[1],
      allOf(
        contains('msg="transcript Vim keys acted"'),
        contains('act=copy'),
        contains('characters=18'),
      ),
    );
    expect(lines[2], contains('msg="transcript Vim keys off" source=app '));
    expect(lines.join('\n'), isNot(contains('cache')));
    await closeView(tester, d);
  }, variant: onMac);
}
