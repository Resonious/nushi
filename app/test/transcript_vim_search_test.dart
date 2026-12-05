import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat_find.dart';
import 'package:nushi/controls/transcript_find.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_app.dart';

// The transcript's Vim keys' search through real key events: `/` through
// the chat's find bar, ⏎ and Esc in it, `n` `N` and `*`, Visual
// extending, and the find bar as it was with the setting off.

/// A question and an answer with "kettle" four times: once in the
/// question, then in brackets, before a full stop and on a line of its
/// own.
final List<Item> _items = [
  userSays('u', 'Where is the kettle kept?'),
  agentSays(
    'a',
    'Fill the (kettle), then boil the kettle.\n\n'
        'A kettle whistles when it boils.\n\n'
        'Nothing else here.',
  ),
];

/// The app on [_items] with the mode entered on the answer's first
/// character.
Future<(Daemon, TranscriptVim)> _normal(WidgetTester tester) async {
  final (d, _) = await vimApp(tester, items: _items);
  await tester.tap(
    find.textContaining('Fill the'),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await vimEsc(tester);
  final vim = vimOf(d);
  expect(vim.mode, VimMode.normal);
  expect(_at(tester, vim), startsWith('Fill the'));
  return (d, vim);
}

/// The text under the cursor, on to its entry's end.
String _at(WidgetTester tester, TranscriptVim vim) =>
    vimFrom(tester, vim.cursor!);

/// The find bar's field.
Finder get _field => find.descendant(
  of: find.byType(FindBar),
  matching: find.byType(EditableText),
);

/// [query] typed in the find bar, then the pause before it's looked for.
Future<void> _typeInBar(WidgetTester tester, String query) async {
  await tester.enterText(_field, query);
  await tester.pump(ChatFind.pause);
  await tester.pump();
  await tester.pump();
}

/// The focus's name.
String? get _focused => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  setUpAll(loadFonts);

  testWidgets('/ opens the find bar with the focus; ⏎ puts the cursor on '
      'the first match after it and gives the focus back; n and N go on '
      'from the cursor, round past either end, counts too', (tester) async {
    final (d, vim) = await _normal(tester);
    final find0 = d.chats['c']!.find;
    await vimType(tester, '/');
    expect(_field, findsOneWidget);
    expect(find0.focus.hasFocus, isTrue);
    expect(vim.mode, VimMode.normal, reason: 'the mode waits');
    expect(vim.pending, '/');
    await _typeInBar(tester, 'kettle');
    expect(find0.hits, hasLength(4));
    expect(_at(tester, vim), startsWith('Fill the'), reason: 'not yet');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(_focused, 'transcript');
    expect(vim.mode, VimMode.normal);
    expect(vim.pending, '');
    expect(
      _at(tester, vim),
      startsWith('kettle), then'),
      reason: 'not the newest',
    );
    expect(_field, findsOneWidget, reason: 'the bar stays for n and N');
    expect(find0.submit, isNull);

    await vimType(tester, 'n');
    expect(_at(tester, vim), startsWith('kettle.'));
    await vimType(tester, 'n');
    expect(_at(tester, vim), startsWith('kettle whistles'));
    await vimType(tester, 'n');
    expect(vim.cursor!.entry, 'u', reason: 'round to the first');
    expect(_at(tester, vim), startsWith('kettle kept?'));
    await vimType(tester, 'N');
    expect(_at(tester, vim), startsWith('kettle whistles'), reason: 'round');
    await vimType(tester, 'N');
    expect(_at(tester, vim), startsWith('kettle.'));
    await vimType(tester, '2n');
    expect(_at(tester, vim), startsWith('kettle kept?'));
    expect(vim.hint, isNull);
    await vimType(tester, r'j$');
    expect(_at(tester, vim), startsWith('.\nA kettle whistles'));
    await vimType(tester, 'n');
    expect(
      _at(tester, vim),
      startsWith('kettle whistles'),
      reason: 'from the cursor, not from the last match',
    );
    await vimType(tester, 'ggN');
    expect(_at(tester, vim), startsWith('kettle whistles'), reason: 'the last');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('⏎ before the typing pause is over looks at once and lands '
      'once the matches are found; ⏎ with nothing typed closes the bar', (
    tester,
  ) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, '/');
    await tester.enterText(_field, 'whistles');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(_at(tester, vim), startsWith('whistles'));
    expect(_focused, 'transcript');

    await vimType(tester, '/');
    await tester.enterText(_field, '');
    await tester.pump(ChatFind.pause);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(_field, findsNothing);
    expect(vim.mode, VimMode.normal);
    expect(_at(tester, vim), startsWith('whistles'));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Esc or × in the bar goes back to the mode with the cursor '
      'where it was, the bar closed', (tester) async {
    final (d, vim) = await _normal(tester);
    final chatFind = d.chats['c']!.find;
    await vimType(tester, 'w');
    final was = vim.cursor;
    await vimType(tester, '/');
    await _typeInBar(tester, 'kettle');
    await vimEsc(tester);
    expect(chatFind.query, isNull);
    expect(_field, findsNothing);
    expect(vim.mode, VimMode.normal);
    expect(vim.cursor, was);
    expect(_focused, 'transcript');

    await vimType(tester, '/');
    await _typeInBar(tester, 'boil');
    await tester.tap(
      find.descendant(
        of: find.byType(FindBar),
        matching: find.byIcon(Icons.close),
      ),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(chatFind.query, isNull);
    expect(vim.mode, VimMode.normal);
    expect(vim.cursor, was);
    expect(_focused, 'transcript');
    expect(vim.pending, '');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('in Visual, ⏎, n and N extend the selection to the match', (
    tester,
  ) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'v/');
    await _typeInBar(tester, 'boil');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(vim.mode, VimMode.visual);
    expect(_at(tester, vim), startsWith('boil the'));
    expect(vimSelected(tester), 'Fill the (kettle), then b');
    await vimType(tester, 'n');
    await tester.pump();
    expect(vimSelected(tester), startsWith('Fill the (kettle)'));
    expect(vimSelected(tester), endsWith('when it b'));
    await vimType(tester, 'N');
    await tester.pump();
    expect(vimSelected(tester), 'Fill the (kettle), then b');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('* looks for the word at the cursor, past punctuation round '
      'it, in the bar, the focus staying; the cursor goes to the match '
      'after it, round to the first', (tester) async {
    final (d, vim) = await _normal(tester);
    final chatFind = d.chats['c']!.find;
    await vimType(tester, 'f(');
    expect(_at(tester, vim), startsWith('(kettle)'));
    await vimType(tester, '*');
    await tester.pump();
    await tester.pump();
    expect(chatFind.query, 'kettle');
    expect(tester.widget<EditableText>(_field).controller.text, 'kettle');
    expect(_focused, 'transcript');
    expect(vim.mode, VimMode.normal);
    expect(_at(tester, vim), startsWith('kettle.'));

    await vimType(tester, '*');
    await tester.pump();
    expect(_at(tester, vim), startsWith('kettle whistles'));
    await vimType(tester, '*');
    await tester.pump();
    expect(vim.cursor!.entry, 'u');
    expect(_at(tester, vim), startsWith('kettle kept?'));

    await vimType(tester, r'$');
    expect(_at(tester, vim), '?');
    await vimType(tester, '*');
    expect(vim.hint, VimHint.nothing, reason: 'no word on the line from here');
    expect(vim.cursor!.entry, 'u');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("* takes the word into an open bar's field", (tester) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, '/');
    await _typeInBar(tester, 'boil');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await vimType(tester, 'gg');
    expect(_at(tester, vim), startsWith('Where is'));
    await vimType(tester, '*');
    await tester.pump();
    await tester.pump();
    expect(d.chats['c']!.find.query, 'Where');
    expect(tester.widget<EditableText>(_field).controller.text, 'Where');
    expect(_focused, 'transcript');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('n and N with no find open flash the pill and move nothing', (
    tester,
  ) async {
    final (d, vim) = await _normal(tester);
    final was = vim.cursor;
    await vimType(tester, 'n');
    expect(vim.hint, VimHint.nothing);
    await vimType(tester, 'N');
    expect(vim.cursor, was);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a click in the transcript while the bar has the focus lets '
      "go of it: its ⏎ steps again; a click in the bar's field then ends "
      'the mode, as ⌘F does', (tester) async {
    final (d, vim) = await _normal(tester);
    final chatFind = d.chats['c']!.find;
    await vimType(tester, '/');
    await _typeInBar(tester, 'kettle');
    // Not a second click of the first.
    await tester.pump(kDoubleTapTimeout);
    await tester.tap(
      find.textContaining('Nothing else'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await tester.pump();
    expect(vim.mode, VimMode.normal);
    expect(_focused, 'transcript');
    expect(vim.pending, '');
    expect(chatFind.submit, isNull);

    await tester.tap(_field, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(vim.mode, VimMode.off);
    final at = chatFind.at;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(chatFind.at, at - 1, reason: '⏎ goes to the older match');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a transcript gone while `/` holds the bar lets go of the '
      "chat's find, which outlives it", (tester) async {
    final (d, _) = await _normal(tester);
    final chatFind = d.chats['c']!.find;
    await vimType(tester, '/');
    await _typeInBar(tester, 'kettle');
    expect(chatFind.submit, isNotNull);
    await tester.pumpWidget(const SizedBox());
    expect(chatFind.submit, isNull);
    chatFind.close();
    expect(tester.takeException(), isNull);
    d.dispose();
  }, variant: onMac);

  testWidgets('with the setting off the find bar is as it was: ⏎ steps '
      'older and nothing else hears it', (tester) async {
    final (d, _) = await vimApp(tester, items: _items, on: false);
    final chatFind = d.chats['c']!.find;
    await tester.tap(
      find.textContaining('Fill the'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyF, cmd: true, settle: false);
    await tester.pump();
    await _typeInBar(tester, 'kettle');
    expect(chatFind.at, 3);
    expect(chatFind.count, '1 of 4');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(chatFind.at, 2);
    expect(chatFind.submit, isNull);
    expect(chatFind.focus.hasFocus, isTrue);
    expect(vimOf(d).mode, VimMode.off);
    await vimEsc(tester);
    expect(chatFind.query, isNull);
    expect(vimOf(d).mode, VimMode.off);
    await closeView(tester, d);
  }, variant: onMac);
}
