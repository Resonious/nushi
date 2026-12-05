import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/settings/settings.dart' show vimKeys;
import 'package:nushi/transcript/items.dart';
import 'package:nushi/transcript/message_actions.dart';
import 'package:nushi/transcript/selection_lines.dart';

import 'fake_daemon.dart';
import 'harness.dart';

final _user = Item(
  id: 'u',
  kind: ItemKind.ITEM_KIND_USER_MESSAGE,
  text: 'Run the suite',
  sent: Int64(fixtureNow.millisecondsSinceEpoch - 75 * 60 * 1000),
);

final _agent = Item(
  id: 'a',
  kind: ItemKind.ITEM_KIND_AGENT_MESSAGE,
  text: 'It **passes**.',
  sent: Int64(fixtureNow.millisecondsSinceEpoch - 60 * 1000),
);

/// [item] of a chat with [items], hovered, and what's copied.
Future<(Daemon, List<String>)> _hovered(
  WidgetTester tester,
  Item item,
  List<Item> items, {
  VoidCallback? onRewind,
  VoidCallback? onFork,
  bool hover = true,
}) async {
  final copied = clipboardCopies(tester);
  final d = await FakeDaemon([]).connect(tester);
  final chat = ChatState('c', '/x')
    ..agent = 'claude'
    ..loaded = true
    ..items.addAll(items);
  await tester.pumpWidget(
    themed(
      SizedBox(
        width: 800,
        child: ItemView(
          item,
          chat,
          d,
          live: false,
          still: false,
          onRewind: onRewind,
          onFork: onFork,
        ),
      ),
    ),
  );
  if (hover) {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(ItemView)));
    await tester.pumpAndSettle();
  }
  return (d, copied);
}

void main() {
  test('a date and time as the tooltip says it', () {
    expect(fullTime(DateTime(2026, 11, 1, 8, 45)), 'Nov 1, 2026, 8:45 AM');
    expect(fullTime(DateTime(2026, 1, 9, 12, 5)), 'Jan 9, 2026, 12:05 PM');
    expect(fullTime(DateTime(2026, 1, 9)), 'Jan 9, 2026, 12:00 AM');
  });

  testWidgets('a user message: sent, then read, its time, Copy and Rewind', (
    tester,
  ) async {
    var rewound = 0;
    final (d, copied) = await _hovered(tester, _user, [
      _user,
    ], onRewind: () => rewound++);
    expect(find.byTooltip('Sent'), findsOneWidget);
    expect(find.text('1h ago'), findsOneWidget);
    expect(
      find.byTooltip(
        fullTime(DateTime.fromMillisecondsSinceEpoch(_user.sent.toInt())),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Copy as Markdown'));
    await tester.pump();
    expect(copied, ['Run the suite']);
    await tester.pump();
    expect(find.text('Copied'), findsOneWidget);
    // Plain: a copy that worked is no failure (no ×, no failure's fill).
    expect(find.byTooltip('Dismiss'), findsNothing);
    await tester.tap(find.byTooltip('Rewind to here\u2002Esc Esc'));
    expect(rewound, 1);
    d.dispose();
  }, variant: onMac);

  testWidgets('with the Vim keys on, Rewind says no key: Esc Esc no '
      'longer opens it', (tester) async {
    vimKeys.value = true;
    var rewound = 0;
    final (d, _) = await _hovered(tester, _user, [
      _user,
    ], onRewind: () => rewound++);
    expect(find.byTooltip('Rewind to here\u2002Esc Esc'), findsNothing);
    await tester.tap(find.byTooltip('Rewind to here'));
    expect(rewound, 1);
    d.dispose();
  }, variant: onMac);

  testWidgets('read once something of the agent’s follows', (tester) async {
    final (d, _) = await _hovered(tester, _user, [_user, _agent]);
    expect(find.byTooltip('Read by Claude'), findsOneWidget);
    expect(find.byTooltip('Sent'), findsNothing);
    d.dispose();
  }, variant: onMac);

  testWidgets('a subagent’s step isn’t the agent reading it', (tester) async {
    final step = Item(
      id: 's',
      kind: ItemKind.ITEM_KIND_AGENT_MESSAGE,
      text: 'Inside',
      parent: 'call',
    );
    final (d, _) = await _hovered(tester, _user, [_user, step]);
    expect(find.byTooltip('Sent'), findsOneWidget);
    d.dispose();
  }, variant: onMac);

  testWidgets('an agent’s message copies its Markdown; no time when unknown', (
    tester,
  ) async {
    final replayed = _agent.deepCopy()..clearSent();
    final (d, copied) = await _hovered(tester, replayed, [replayed]);
    expect(find.textContaining('ago'), findsNothing);
    await tester.tap(find.byTooltip('Copy as Markdown'));
    await tester.pump();
    expect(copied, ['It **passes**.']);
    d.dispose();
  }, variant: onMac);

  testWidgets('nothing moves as the pointer comes', (tester) async {
    final (still, _) = await _hovered(tester, _user, [_user], hover: false);
    final height = tester.getSize(find.byType(ItemView)).height;
    expect(find.byTooltip('Copy as Markdown'), findsNothing);
    still.dispose();
    await tester.pumpWidget(const SizedBox());
    final (d, _) = await _hovered(tester, _user, [_user]);
    expect(find.byTooltip('Copy as Markdown'), findsOneWidget);
    expect(tester.getSize(find.byType(ItemView)).height, height);
    d.dispose();
  }, variant: onMac);

  testWidgets('a selection over a hovered message holds no time', (
    tester,
  ) async {
    // Text that shows inside a selection joins it, but only between two
    // selected texts: the user's message, then two of the agent's.
    final last = Item(
      id: 'b',
      kind: ItemKind.ITEM_KIND_AGENT_MESSAGE,
      text: 'Done here.',
    );
    final items = [_user, _agent, last];
    final d = await FakeDaemon([]).connect(tester);
    final chat = ChatState('c', '/x')
      ..agent = 'claude'
      ..loaded = true
      ..items.addAll(items);
    await tester.pumpWidget(
      themed(
        SizedBox(
          width: 800,
          child: SelectionArea(
            child: Column(
              children: [
                for (final item in items)
                  ItemView(item, chat, d, live: false, still: false),
              ],
            ),
          ),
        ),
      ),
    );
    tester
        .state<SelectableRegionState>(find.byType(SelectableRegion))
        .selectAll(SelectionChangedCause.keyboard);
    await tester.pump();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Run the suite')));
    await tester.pumpAndSettle();
    expect(find.text('1h ago'), findsOneWidget);
    final copied = selectionLines(
      tester.renderObject(find.byType(SelectableRegion)),
    );
    expect(copied, contains('Run the suite'));
    expect(copied, contains('Done here.'));
    expect(copied, isNot(contains('ago')));
    d.dispose();
  }, variant: onMac);
}
