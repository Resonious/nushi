import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/actions/palette.dart';
import 'package:nushi/controls/menu.dart' show openMenus;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/transcript.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'long_chat.dart';
import 'transcript_vim_app.dart';

// The transcript's Vim keys and what else takes keys or the focus: ⌃[
// as Esc, a menu open over the transcript, Tab and the palette taking
// the focus, and a chat putting back the place it was left at.

/// The app with the mode entered: a click in the transcript, then Esc.
Future<(Daemon, FakeDaemon, TranscriptVim)> _normal(
  WidgetTester tester, {
  bool busy = false,
}) async {
  final (d, fake) = await vimApp(tester, busy: busy);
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

/// Control and [ (Vim's other Esc).
Future<void> _ctrlBracket(WidgetTester tester) =>
    press(tester, LogicalKeyboardKey.bracketLeft, ctrl: true, settle: false);

void main() {
  setUpAll(loadFonts);

  testWidgets('⌃[ is Esc: from Visual back to Normal, in Normal a hint, '
      'never a stop', (tester) async {
    final (d, fake, vim) = await _normal(tester, busy: true);
    await vimType(tester, 've');
    expect(vimSelected(tester), 'The');
    await _ctrlBracket(tester);
    await tester.pump();
    expect(vim.mode, VimMode.normal);
    expect(vimSelected(tester), '');
    await _ctrlBracket(tester);
    await tester.pump();
    expect(vim.mode, VimMode.normal);
    expect(vim.hint, VimHint.nothing);
    expect(vimStops(fake), 0);
    await closeView(tester, d);
  }, variant: macAndLinux);

  testWidgets("while a menu is open the mode's keys pass: j moves nothing", (
    tester,
  ) async {
    final (d, _, vim) = await _normal(tester);
    final was = vim.cursor;
    openMenus.value = 1;
    addTearDown(() => openMenus.value = 0);
    await vimType(tester, 'j');
    expect(vim.cursor, was);
    expect(vim.hint, isNull);

    openMenus.value = 0;
    await vimType(tester, 'j');
    expect(vim.cursor, isNot(was));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Tab passes: the mode stays while the focus is on a control '
      'in the transcript, and ends as it leaves the transcript', (
    tester,
  ) async {
    final (d, _, vim) = await _normal(tester);
    final transcript = FocusManager.instance.primaryFocus!;
    bool inside() {
      final now = FocusManager.instance.primaryFocus!;
      return now == transcript || now.ancestors.contains(transcript);
    }

    var tabs = 0;
    while (vim.mode != VimMode.off && tabs < 40) {
      expect(inside(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      tabs++;
    }
    expect(vim.mode, VimMode.off);
    expect(inside(), isFalse);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('the palette taking the focus ends the mode', (tester) async {
    final (d, _, vim) = await _normal(tester);
    await press(tester, LogicalKeyboardKey.keyK, cmd: true);
    expect(find.byType(Palette), findsOne);
    expect(vim.mode, VimMode.off);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('while a chat puts back the place it was left at, the mode '
      "can't start; once it shows, it can", (tester) async {
    viewport(tester, const Size(1400, 900));
    vimKeys.value = true;
    showDetails.value = false;
    final chats = [
      for (final id in ['a', 'b']) chat(id, 'claude', 'Chat $id'),
    ];
    final fake = FakeDaemon(chats)
      ..answer = (input) => input is GetChatRequest
          ? GetChatResponse(
              chat: chats.firstWhere((c) => c.id == input.chatId),
              items: longChat(input.chatId, turns: 60),
              status: ChatStatus(),
            )
          : null;
    final d = await fake.connect(tester);
    d.select('a');
    await tester.pumpWidget(NushiApp(daemon: d));
    await tester.pumpAndSettle();
    final scroll = find
        .descendant(
          of: find.byType(Transcript),
          matching: find.byType(SingleChildScrollView),
        )
        .first;
    final p = tester.widget<SingleChildScrollView>(scroll).controller!.position;
    p.jumpTo(p.maxScrollExtent * 0.5);
    await tester.drag(scroll, const Offset(0, 40));
    await tester.pumpAndSettle();

    d.select('b');
    await tester.pumpAndSettle();
    d.select('a');
    await tester.pump();
    final vim = TranscriptVim.of(d.chats['a']!)!;
    // Unseen as it fills in up to the place.
    expect(
      tester
          .widget<Opacity>(
            find.ancestor(of: scroll, matching: find.byType(Opacity)).first,
          )
          .opacity,
      0,
    );
    expect(vim.enter(), isFalse);
    await tester.pump();
    expect(vim.mode, VimMode.off);
    expect(find.text('Nothing to select yet'), findsOne);

    await tester.pumpAndSettle();
    expect(vim.enter(), isTrue);
    expect(vim.mode, VimMode.normal);
    vim.leave();
    await closeView(tester, d);
  }, variant: onMac);
}
