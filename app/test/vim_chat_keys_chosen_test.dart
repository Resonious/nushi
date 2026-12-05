import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/rewind_picker.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/controls/controls.dart' show withKey;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show Item;
import 'package:nushi/keys/vim_chat_keys.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_app.dart';

// The chat's enter and stop keys chosen in place of Esc and Control and
// C (vim_chat_keys.dart, ADR 0157): the chosen enter key starts Normal
// mode from the box and the transcript, and Esc then does nothing there,
// never a stop or Rewind; the chosen stop key stops the turn from the box
// and through the mode, which Control and C no longer does, and Stop's
// words name it. And an action's chosen two keys with Control and a
// letter second, which the mode reads as its second key; and one saved
// by hand that the app keeps, which the mode passes on.

/// [vimApp] with the message box focused, as after a click on it.
Future<(Daemon, FakeDaemon)> _inBox(
  WidgetTester tester, {
  bool busy = false,
  List<Item>? items,
}) async {
  final app = await vimApp(tester, busy: busy, items: items);
  await tester.tap(
    find.descendant(
      of: find.byType(Composer),
      matching: find.byType(TextField),
    ),
  );
  await tester.pump();
  return app;
}

/// Control and [key].
Future<void> _ctrl(WidgetTester tester, LogicalKeyboardKey key) =>
    press(tester, key, ctrl: true, settle: false);

void main() {
  setUpAll(loadFonts);

  testWidgets('the enter key moved to Control and I: it enters from the '
      'box and the transcript; Esc in the box then neither stops the turn '
      'nor opens Rewind', (tester) async {
    vimBindings.value = {
      'enter': ['Ctrl+I'],
    };
    final (d, fake) = await _inBox(tester, busy: true);
    final vim = vimOf(d);
    await vimEsc(tester);
    await vimEsc(tester);
    await tester.pumpAndSettle();
    expect(vim.mode, VimMode.off);
    expect(vimStops(fake), 0);
    expect(find.byType(RewindPicker), findsNothing);
    expect(vimBox(tester).hasFocus, isTrue);

    await _ctrl(tester, LogicalKeyboardKey.keyI);
    expect(vim.mode, VimMode.normal);
    expect(vimBox(tester).hasFocus, isFalse);
    // Esc in the mode is still Back to Normal's.
    await vimType(tester, 'v');
    await vimEsc(tester);
    expect(vim.mode, VimMode.normal);

    // Off, with the transcript's focus: the enter key, not Esc.
    vim.leave();
    await tester.tap(
      find.textContaining('A second paragraph'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await vimEsc(tester);
    expect(vim.mode, VimMode.off);
    expect(vimStops(fake), 0);
    await _ctrl(tester, LogicalKeyboardKey.keyI);
    expect(vim.mode, VimMode.normal);
    await closeView(tester, d);
  }, variant: macAndLinux);

  testWidgets('the stop key moved to Control and M: it stops from the box '
      'and through the mode, which keeps on; Control and C stops '
      'nothing', (tester) async {
    vimBindings.value = {
      'stop': ['Ctrl+M'],
    };
    final (d, fake) = await _inBox(tester, busy: true);
    final key = defaultTargetPlatform == TargetPlatform.linux ? 'Ctrl+M' : '⌃M';
    expect(stopKeyText, key);
    expect(find.byTooltip(withKey('Stop', key)), findsOne);
    await _ctrl(tester, LogicalKeyboardKey.keyC);
    expect(vimStops(fake), 0);
    await _ctrl(tester, LogicalKeyboardKey.keyM);
    expect(vimStops(fake), 1);
    await tester.pumpAndSettle();
    await vimEsc(tester);
    final vim = vimOf(d);
    expect(vim.mode, VimMode.normal);
    await _ctrl(tester, LogicalKeyboardKey.keyC);
    expect(vimStops(fake), 1);
    await _ctrl(tester, LogicalKeyboardKey.keyM);
    expect(vimStops(fake), 2);
    expect(vim.mode, VimMode.normal);
    expect(vim.hint, isNull, reason: 'passed on, not swallowed');
    await closeView(tester, d);
  }, variant: macAndLinux);

  testWidgets('an action given g then Control and a letter runs from those '
      'two keys', (tester) async {
    vimBindings.value = {
      'first': ['g', 'Ctrl+E'],
    };
    final (d, _) = await vimApp(tester);
    await tester.tap(
      find.textContaining('A second paragraph'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await vimEsc(tester);
    final vim = vimOf(d);
    await vimType(tester, 'g');
    await _ctrl(tester, LogicalKeyboardKey.keyE);
    expect(vim.cursor!.entry, 'u', reason: 'the first character');
    expect((vim.cursor!.offset, vim.hint, vim.pending), (0, null, ''));
    await closeView(tester, d);
  }, variant: macAndLinux);

  testWidgets('where Control is the command key, a Control key the app '
      'keeps, saved by hand for an action, goes to the app', (tester) async {
    vimBindings.value = {
      'down': ['Ctrl+F'],
    };
    final (d, _) = await vimApp(tester);
    await tester.tap(
      find.textContaining('A second paragraph'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await vimEsc(tester);
    expect(vimOf(d).mode, VimMode.normal);
    await _ctrl(tester, LogicalKeyboardKey.keyF);
    expect(d.chats['c']!.find.query, isNotNull, reason: 'Find');
    expect(vimOf(d).mode, VimMode.off);
    await closeView(tester, d);
  }, variant: onLinux);

  testWidgets("a stop key changed while the chat shows: Stop's tooltip "
      'follows at once', (tester) async {
    final (d, _) = await _inBox(tester, busy: true);
    expect(find.byTooltip(withKey('Stop', '⌃C')), findsOne);
    vimBindings.value = {
      'stop': ['Ctrl+M'],
    };
    await tester.pumpAndSettle();
    expect(find.byTooltip(withKey('Stop', '⌃M')), findsOne);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('on the Mac with the stop key off C, Control and C copies '
      'a selection again', (tester) async {
    vimKeys.value = true;
    expect(controlCopies, isFalse);
    vimBindings.value = {
      'stop': ['Ctrl+M'],
    };
    expect(controlCopies, isTrue);
  }, variant: onMac);
}
