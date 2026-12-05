import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/actions/palette.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/side_chat.dart';
import 'package:nushi/composer/command_mode.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// Fork chat (the chat's menu, the palette), Fork from here (an agent
// message, on hover) and a side chat's Keep as chat (ADR 0067).

const ItemKind _user = ItemKind.ITEM_KIND_USER_MESSAGE;
const ItemKind _agent = ItemKind.ITEM_KIND_AGENT_MESSAGE;

/// The app on chat c, whose agent [canFork] (and forks at messages):
/// a question, the agent's forkable answer, then one it can't fork at.
Future<(Daemon, FakeDaemon)> _app(
  WidgetTester tester, {
  bool canFork = true,
  Size size = const Size(1400, 800),
  Brightness? brightness,
}) async {
  paneWidths.value = {};
  showDetails.value = false;
  final c = chat('c', 'claude', 'Fix the login redirect');
  final status = ChatStatus(canFork: canFork, canRewind: canFork);
  final fake = FakeDaemon([c])
    ..answer = (input) => switch (input) {
      GetChatRequest(chatId: 'c') => GetChatResponse(
        chat: c,
        status: status,
        items: [
          Item(id: 'u1', kind: _user, text: 'Why keep the query string?'),
          Item(
            id: 'm1',
            kind: _agent,
            text: 'So the page you asked for opens after you sign in.',
            forkable: true,
          ),
          Item(id: 'u2', kind: _user, text: 'Drop it for the logout page.'),
          Item(id: 'item-3', kind: _agent, text: 'Done.'),
        ],
      ),
      _ => null,
    };
  final d = await openApp(tester, fake, size: size, brightness: brightness);
  // The list carries no status: the chat's event does.
  fake.emit(EventsResponse(chatId: 'c', seq: Int64(9), status: status));
  await tester.pumpAndSettle();
  return (d, fake);
}

/// The forks asked for, as chat:item.
List<String> _forks(FakeDaemon fake) => [
  for (final f in fake.calls.whereType<ForkAsChatRequest>())
    '${f.chatId}:${f.itemId}',
];

Future<void> _palette(WidgetTester tester) async {
  await press(tester, LogicalKeyboardKey.keyK, cmd: true);
  await tester.enterText(
    find.descendant(of: find.byType(Palette), matching: find.byType(TextField)),
    'fork',
  );
  await tester.pump();
}

/// The mouse, over [target]; the same one the next time.
Future<void> _hover(WidgetTester tester, Finder target) async {
  var mouse = _mice[tester];
  if (mouse == null) {
    mouse = _mice[tester] = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: Offset.zero);
    addTearDown(() async {
      await _mice.remove(tester)?.removePointer();
    });
  }
  await mouse.moveTo(tester.getCenter(target));
  await tester.pumpAndSettle();
}

final _mice = <WidgetTester, TestGesture>{};

Finder get _forkHere =>
    find.byTooltip('Fork from here: a new chat up to this message');

void main() {
  setUpAll(loadFonts);

  testWidgets('Fork in the chat menu forks all of it and shows the fork', (
    tester,
  ) async {
    final (d, fake) = await _app(tester);
    await tester.tap(find.byTooltip('Chat menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fork'));
    await tester.pumpAndSettle();
    expect(_forks(fake), ['c:']);
    expect(d.selectedId, 'fork');
    expect(find.text('Fix the login redirect (fork)'), findsWidgets);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Fork chat in the palette; not offered when the agent can’t', (
    tester,
  ) async {
    var (d, fake) = await _app(tester);
    await _palette(tester);
    await tester.tap(find.text('Fork chat'));
    await tester.pumpAndSettle();
    expect(_forks(fake), ['c:']);
    await closeView(tester, d);

    (d, fake) = await _app(tester, canFork: false);
    await _palette(tester);
    expect(find.text('Fork chat'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Chat menu'));
    await tester.pumpAndSettle();
    expect(find.text('Fork'), findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Fork from here on a forkable agent message, on hover', (
    tester,
  ) async {
    final (d, fake) = await _app(tester);
    await _hover(tester, find.text('Done.'));
    expect(_forkHere, findsNothing); // no messageId: no fork point
    await _hover(tester, find.textContaining('So the page you asked'));
    // In the row under the message.
    expect(
      tester.getRect(_forkHere).top,
      greaterThanOrEqualTo(
        tester.getRect(find.textContaining('So the page you asked')).bottom,
      ),
    );
    await tester.tap(_forkHere);
    await tester.pumpAndSettle();
    expect(_forks(fake), ['c:m1']);
    expect(d.selectedId, 'fork');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('no Fork from here when the agent can’t fork', (tester) async {
    final (d, _) = await _app(tester, canFork: false);
    await _hover(tester, find.textContaining('So the page you asked'));
    expect(_forkHere, findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Keep as chat: the side pane closes, the chat stays, a toast '
      'goes to the kept chat', (tester) async {
    final (d, fake) = await _app(tester);
    _side(d, fake);
    await tester.pumpAndSettle();
    // In the header, before its − and ×, at the pane's edge.
    final keep = tester.getRect(find.text('Keep as chat'));
    expect(
      keep.right,
      lessThan(tester.getRect(find.byIcon(Icons.remove)).left),
    );
    expect(
      tester.getRect(find.byIcon(Icons.close)).right,
      greaterThan(1400 - NushiTheme.windowPad - NushiTheme.gutter - 8),
    );
    // Not during its turn.
    fake.emit(_sideStatus(1, busy: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep as chat'));
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<KeepSideChatRequest>(), isEmpty);
    fake.emit(_sideStatus(2));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Keep as chat'));
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<KeepSideChatRequest>().single.chatId, 's');
    expect(find.byType(SideChat), findsNothing);
    expect(d.chats['c']!.side.value, isNull);
    expect(fake.calls.whereType<CloseSideChatRequest>(), isEmpty);
    expect(d.selectedId, 'c');
    expect(find.text('The side chat is now a chat in the sidebar'), findsOne);
    await tester.tap(find.text('Go to chat'));
    await tester.pumpAndSettle();
    expect(d.selectedId, 'kept');
    await closeView(tester, d);
  }, variant: onMac);

  // The toast Keep as chat leaves, with its Go to chat, to look at
  // (`make renders`): the app's one toast (toast.dart).
  for (final (what, size) in [
    ('wide', const Size(1700, 900)),
    ('narrow', const Size(720, 800)),
  ]) {
    for (final b in renderThemes) {
      testWidgets('the kept side chat’s toast, $what, ${b.name}', (
        tester,
      ) async {
        final (d, fake) = await _app(tester, size: size, brightness: b);
        _side(d, fake);
        await tester.pumpAndSettle();
        fake.emit(_sideStatus(1));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Keep as chat'));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(Button, 'Go to chat'), findsOne);
        expectTextInside(tester, size.width);
        await render(
          tester,
          find.byType(NushiApp),
          'fork_kept_toast_${what}_${b.name}',
        );
        await closeView(tester, d);
      }, variant: onMac);
    }
  }

  testWidgets("a side chat's box has no command mode: its pane has no "
      'terminal panel', (tester) async {
    final (d, fake) = await _app(tester);
    _side(d, fake);
    await tester.pumpAndSettle();
    fake.emit(_sideStatus(1));
    await tester.pumpAndSettle();
    final box = find.descendant(
      of: find.byType(SideChat),
      matching: find.byType(TextField),
    );
    await tester.enterText(box, '!git log');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(SideChat),
        matching: find.byType(CommandMark),
      ),
      findsNothing,
    );
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Keep as chat keeps what was half written in the side box in '
      'the kept chat’s', (tester) async {
    final (d, fake) = await _app(tester);
    _side(d, fake);
    await tester.pumpAndSettle();
    fake.emit(_sideStatus(1));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(SideChat),
        matching: find.byType(TextField),
      ),
      'and the 404 page?',
    );
    await tester.tap(find.text('Keep as chat'));
    await tester.pumpAndSettle();
    expect(d.chats['kept']!.draft.text.text, 'and the 404 page?');
    // The chat the side chat came from keeps its own (empty) box.
    expect(d.chats['c']!.draft.text.text, isEmpty);
    await tester.tap(find.text('Go to chat'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'and the 404 page?'), findsOne);
    await closeView(tester, d);
  }, variant: onMac);

  for (final (name, brightness) in [
    if (rendering) ('light', Brightness.light),
    ('dark', Brightness.dark),
  ]) {
    for (final (what, size) in [
      ('wide', const Size(1700, 900)),
      ('narrow', const Size(720, 800)),
    ]) {
      testWidgets('the menu, $what ($name)', (tester) async {
        final (d, _) = await _app(tester, size: size, brightness: brightness);
        await tester.tap(find.byTooltip('Chat menu'));
        await tester.pumpAndSettle();
        _inside(tester, find.text('Fork'), size);
        await render(tester, find.byType(NushiApp), 'fork_menu_${what}_$name');
        await closeView(tester, d);
      }, variant: onMac);

      testWidgets('the palette, $what ($name)', (tester) async {
        final (d, _) = await _app(tester, size: size, brightness: brightness);
        await _palette(tester);
        _inside(tester, find.text('Fork chat'), size);
        await render(
          tester,
          find.byType(NushiApp),
          'fork_palette_${what}_$name',
        );
        await closeView(tester, d);
      }, variant: onMac);

      testWidgets('Fork from here, $what ($name)', (tester) async {
        final (d, _) = await _app(tester, size: size, brightness: brightness);
        await _hover(tester, find.textContaining('So the page you asked'));
        _inside(tester, _forkHere, size);
        await render(tester, find.byType(NushiApp), 'fork_here_${what}_$name');
        await closeView(tester, d);
      }, variant: onMac);

      testWidgets('the side chat header, $what ($name)', (tester) async {
        final (d, fake) = await _app(
          tester,
          size: size,
          brightness: brightness,
        );
        _side(d, fake);
        await tester.pumpAndSettle();
        _inside(tester, find.text('Keep as chat'), size);
        await render(
          tester,
          find.byType(NushiApp),
          'fork_keep_side_${what}_$name',
        );
        await closeView(tester, d);
      }, variant: onMac);
    }
  }
}

/// [f], one widget, shown whole inside a window of [size].
void _inside(WidgetTester tester, Finder f, Size size) {
  final r = tester.getRect(f);
  expect(r.left, greaterThanOrEqualTo(0));
  expect(r.right, lessThanOrEqualTo(size.width));
  expect(r.bottom, lessThanOrEqualTo(size.height));
}

/// Opens a side chat s on chat c, with a question and its answer in it,
/// on [fake] too.
ChatState _side(Daemon d, FakeDaemon fake) {
  fake.sides['s'] = 'c';
  final side = ChatState('s', '/Users/me/nushi')
    ..agent = 'claude'
    ..loaded = true;
  side.items.addAll([
    Item(id: 'su', kind: _user, text: 'Does the logout page need it?'),
    Item(id: 'sm', kind: _agent, text: 'No: it never redirects back.'),
  ]);
  d.chats['c']!.side.value = side;
  return side;
}

/// The side chat's status event [seq]: a turn runs while [busy].
EventsResponse _sideStatus(int seq, {bool busy = false}) => EventsResponse(
  chatId: 's',
  seq: Int64(seq),
  status: ChatStatus(busy: busy, canFork: true),
);
