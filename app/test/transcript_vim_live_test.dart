import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/transcript_selection.dart';
import 'package:nushi/transcript_vim.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'long_chat.dart';
import 'transcript_vim_app.dart';

// The transcript's Vim keys while the transcript changes under them: text
// streaming in, the view holding still, the selection sent again, and
// the mouse.

int _seq = 100;

/// [text] streamed into chat c's agent message [id], or the message
/// replaced by it.
EventsResponse _chunk(String id, String text, {bool append = true}) =>
    EventsResponse(
      chatId: 'c',
      seq: Int64(++_seq),
      item: ItemEvent(item: agentSays(id, text), append: append),
    );

/// The app with the mode entered: a click in [on]'s text, then Esc.
Future<(Daemon, FakeDaemon, TranscriptVim)> _normal(
  WidgetTester tester, {
  List<Item>? items,
  bool busy = false,
  String on = 'A second paragraph',
}) async {
  final (d, fake) = await vimApp(tester, items: items, busy: busy);
  await tester.tap(find.textContaining(on).last, kind: PointerDeviceKind.mouse);
  await tester.pump();
  await vimEsc(tester);
  final vim = vimOf(d);
  expect(vim.mode, VimMode.normal);
  return (d, fake, vim);
}

ScrollPosition _scroll(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(TranscriptSelection),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

/// A long chat whose last message, z, streams.
final List<Item> _long = [
  ...longChat('c', turns: 6),
  agentSays('z', 'The stream starts here and goes on.'),
];

void main() {
  setUpAll(loadFonts);

  testWidgets('a paragraph that turns into a list keeps the cursor in its '
      'entry', (tester) async {
    final (d, fake, vim) = await _normal(tester);
    await vimType(tester, 'w');
    fake.emit(_chunk('a', '- The cache\n- is warm.', append: false));
    await tester.pumpAndSettle();
    await vimType(tester, 'l');
    expect(vim.cursor!.entry, 'a');
    expect(vimFrom(tester, vim.cursor!), startsWith(' cache'));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('in the mode, pacing holds: what streams shows whole at once', (
    tester,
  ) async {
    final (d, fake) = await vimApp(tester, items: _long, busy: true);
    fake.emit(_chunk('z', ' A first chunk.'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(vimText(tester, 'z'), isNot(contains('A first chunk.')));
    await tester.pumpAndSettle();

    await tester.tap(
      find.textContaining('The stream starts'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await vimEsc(tester);
    fake.emit(_chunk('z', ' A second chunk.'));
    await tester.pump();
    expect(vimText(tester, 'z'), contains('A first chunk. A second chunk.'));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('the view holds on entry and at the bottom after G', (
    tester,
  ) async {
    final (d, fake, _) = await _normal(
      tester,
      items: _long,
      busy: true,
      on: 'The stream starts',
    );
    final p = _scroll(tester);
    final at = p.pixels;
    fake.emit(_chunk('z', '\n\nA new paragraph that streams in below.'));
    await tester.pumpAndSettle();
    expect(p.pixels, at);
    expect(p.maxScrollExtent, greaterThan(at));

    await vimType(tester, 'G');
    expect(p.pixels, p.maxScrollExtent);
    final bottom = p.pixels;
    fake.emit(_chunk('z', '\n\nOne more paragraph below that.'));
    await tester.pumpAndSettle();
    expect(p.pixels, bottom);
    expect(p.maxScrollExtent, greaterThan(bottom));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a click moves the cursor in Normal, and in Visual drops the '
      'selection for Normal', (tester) async {
    final (d, _, vim) = await _normal(tester);
    await tester.pump(kDoubleTapTimeout); // a click, not a double-click
    await tester.tapAt(
      vimAt(tester, 'paragraph'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(vim.mode, VimMode.normal);
    expect(vimFrom(tester, vim.cursor!), startsWith('paragraph here.'));

    await vimType(tester, 've');
    expect(vimSelected(tester), 'paragraph');
    await tester.pump(kDoubleTapTimeout);
    await tester.tapAt(vimAt(tester, 'first'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(vim.mode, VimMode.normal);
    expect(vimSelected(tester), '');
    expect(vimFrom(tester, vim.cursor!), startsWith('first item'));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a drag or a double-click ends the mode, its selection kept', (
    tester,
  ) async {
    final (d, _, vim) = await _normal(tester);
    await tester.pump(kDoubleTapTimeout);
    final mouse = await tester.startGesture(
      vimAt(tester, 'second paragraph'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await mouse.moveTo(vimAt(tester, 'second paragraph', end: true));
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    expect(vim.mode, VimMode.off);
    expect(vimSelected(tester), 'second paragraph');

    await tester.pump(kDoubleTapTimeout);
    await tester.tap(
      find.textContaining('A second paragraph'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(kDoubleTapTimeout);
    await vimEsc(tester);
    expect(vim.mode, VimMode.normal);
    final word = vimAt(tester, 'warm');
    await tester.tapAt(word, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(word, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(vim.mode, VimMode.off);
    expect(vimSelected(tester), 'warm');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('the cursor is kept for the chat: entering again from the box '
      'finds it', (tester) async {
    final (d, _, vim) = await _normal(tester);
    await vimType(tester, 'jw');
    final was = vim.cursor;
    expect(vimFrom(tester, was!), startsWith('second paragraph'));
    await vimType(tester, 'i');
    expect(vim.mode, VimMode.off);
    expect(vim.enter(), isTrue);
    await tester.pump();
    expect(vim.mode, VimMode.normal);
    expect(vim.cursor, was);
    await closeView(tester, d);
  }, variant: onMac);
}
