import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/transcript/transcript_selection.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';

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

/// What the model's anchor and cursor hold in entry a, as Visual takes
/// them in.
String _model(WidgetTester tester, TranscriptVim vim) {
  final (from, to) = vim.anchor!.offset < vim.cursor!.offset
      ? (vim.anchor!, vim.cursor!)
      : (vim.cursor!, vim.anchor!);
  return vimText(tester, to.entry).substring(from.offset, to.offset + 1);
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

  testWidgets('the selected message streaming more, a shift above and a '
      "prefix: two frames later the model's characters are selected", (
    tester,
  ) async {
    final (d, fake, vim) = await _normal(tester);
    await vimType(tester, 'wve');
    expect(vimSelected(tester), 'cache');

    fake.emit(_chunk('a', '\n\nMore words at the end.'));
    await tester.pump();
    await tester.pump();
    expect(vimSelected(tester), 'cache');

    fake.emit(
      EventsResponse(
        chatId: 'c',
        seq: Int64(++_seq),
        item: ItemEvent(
          item: userSays('u', 'How warm is the cache?\n\nAnd a second line.'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(vimSelected(tester), 'cache');

    fake.emit(_chunk('a', 'Now: $vimAnswer', append: false));
    await tester.pump();
    await tester.pump();
    expect(vimSelected(tester), _model(tester, vim));
    expect(vimSelected(tester), ' The ');
    await closeView(tester, d);
  }, variant: onMac);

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

  testWidgets('Visual survives a wheel to the bottom and the stream it '
      'follows; the next key holds the view again', (tester) async {
    final (d, fake, vim) = await _normal(
      tester,
      items: _long,
      busy: true,
      on: 'The stream starts',
    );
    final p = _scroll(tester);
    await vimType(tester, 'wvb');
    final selected = vimSelected(tester);
    expect(selected, isNotEmpty);
    // A wheel to the bottom follows the stream again until the next key.
    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: tester.getCenter(find.byType(TranscriptSelection)),
        scrollDelta: const Offset(0, 4000),
      ),
    );
    await tester.pumpAndSettle();
    fake.emit(_chunk('z', ' And on.'));
    await tester.pumpAndSettle();
    expect(p.pixels, p.maxScrollExtent);
    expect(vimSelected(tester), selected);

    await vimType(tester, 'l');
    final held = p.pixels;
    fake.emit(_chunk('z', '\n\nThe last paragraph.'));
    await tester.pumpAndSettle();
    expect(p.pixels, held);
    expect(p.maxScrollExtent, greaterThan(held));
    expect(vim.mode, VimMode.visual);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets(r'a code line wider than the view: $ scrolls it sideways and '
      'Visual keeps its selection', (tester) async {
    final wide = List.generate(40, (i) => 'w$i').join(' ');
    final (d, _, vim) = await _normal(
      tester,
      items: [
        userSays('u', 'Show the long line.'),
        agentSays('a', 'Here:\n\n```\nshort\nlong = "$wide end"\n```'),
      ],
      on: 'Here',
    );
    await vimType(tester, 'jjv');
    expect(vimSelected(tester), 'l');
    await vimType(tester, r'$');
    await tester.pumpAndSettle();
    final code = tester
        .stateList<ScrollableState>(
          find.descendant(
            of: find.byType(TranscriptSelection),
            matching: find.byType(Scrollable),
          ),
        )
        .where((s) => s.position.axis == Axis.horizontal)
        .single;
    expect(code.position.pixels, greaterThan(0));
    expect(vimSelected(tester), 'long = "$wide end"');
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
