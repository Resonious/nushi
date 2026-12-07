// A task opened in a side chat (its subagent's card, its workflow's) opens
// its pane right of the side chat, the side chat's own, beside the chat's
// own task pane; the layout and its renders (`make renders
// TEST=test/side_task_pane_test.dart`).

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/chat_area.dart';
import 'package:nushi/chats/chat_panes.dart';
import 'package:nushi/chats/chat_view.dart';
import 'package:nushi/chats/side_chat.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/tasks/subagent_pane.dart';
import 'package:nushi/tasks/workflow_pane.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'panes_app.dart';
import 'workflow_card_test.dart' show workflowCall;
import 'workflow_pane_test.dart' show agents;

/// What the side chat holds: a question, a subagent's call with a step,
/// and a workflow that ran.
List<Item> get _sideItems => [
  Item(
    id: 'su',
    kind: ItemKind.ITEM_KIND_USER_MESSAGE,
    text: 'Which tests cover the redirect?',
  ),
  Item(
    id: 'sa',
    kind: ItemKind.ITEM_KIND_TOOL_CALL,
    agent: 'Explore',
    title: 'Find the redirect tests',
    status: 'completed',
    subagent: Subagent(state: 'done', result: 'Two, in `auth/`.'),
  ),
  Item(
    id: 'sr',
    kind: ItemKind.ITEM_KIND_TOOL_CALL,
    parent: 'sa',
    title: 'Read auth/redirect_test.go',
    status: 'completed',
  ),
  workflowCall('done', id: 'sw')..workflow.name = 'check-the-tests',
];

/// The app at [width] on chat c ([panesItems]), the sidebar and details
/// hidden, with a side chat open holding [_sideItems]; it answers the
/// side chat's workflow.
Future<(Daemon, FakeDaemon, ChatState, ChatState)> _app(
  WidgetTester tester, {
  double width = 1700,
  Brightness? brightness,
}) async {
  final (d, fake) = await panesApp(
    tester,
    width: width,
    details: false,
    brightness: brightness,
  );
  fake.on(
    (input) => switch (input) {
      GetWorkflowRequest() => GetWorkflowResponse(
        workflow: workflowCall('done').workflow,
        agents: agents,
      ),
      _ => null,
    },
  );
  final c = d.chats['c']!;
  final side = ChatState('s', '/Users/me/nushi')
    ..agent = 'claude'
    ..loaded = true
    ..items.addAll(_sideItems);
  c.side.value = side;
  await tester.pumpAndSettle();
  return (d, fake, c, side);
}

/// What's inside the side chat.
Finder _inSide(Finder f) =>
    find.descendant(of: find.byType(SideChat), matching: f);

/// Opens the side chat's subagent's pane by its card.
Future<void> _openSubagent(WidgetTester tester) async {
  await tester.tap(_inSide(find.byTooltip('Open its steps')));
  await tester.pumpAndSettle();
}

/// Opens the side chat's workflow's pane by its card.
Future<void> _openWorkflow(WidgetTester tester) async {
  await tester.tap(_inSide(find.byTooltip('Open its agents')));
  await tester.pumpAndSettle();
}

/// The subagent pane showing [chat]'s call [id].
Finder _subagent(ChatState chat, String id) => find.byWidgetPredicate(
  (w) => w is SubagentPane && w.chat == chat && w.id == id,
);

/// The workflow pane showing [chat]'s call [id].
Finder _workflow(ChatState chat, String id) => find.byWidgetPredicate(
  (w) => w is WorkflowPane && w.chat == chat && w.id == id,
);

/// The chat's area, the panes' room.
Rect _area(WidgetTester tester) => tester.getRect(find.byType(ChatArea));

/// [pane]'s × (its top row's Close).
Finder _close(Finder pane) =>
    find.descendant(of: pane, matching: find.byTooltip('Close'));

void main() {
  setUpAll(loadFonts);

  testWidgets("a side chat's task lies right of it, before the chat's own "
      'panes', (tester) async {
    final d = await FakeDaemon([chat('c', 'claude', 'Fix it')]).connect(tester);
    final c = d.chats['c']!;
    final side = ChatState('s', '/Users/me')
      ..loaded = true
      ..items.addAll(_sideItems);
    List<String> names({bool browser = false}) => [
      for (final p in openPanes(c, d, browser: browser)) p.name,
    ];
    // A task pane without its side chat placed is no pane.
    side.pane.value = 'sa';
    expect(names(), isEmpty);
    c.side.value = side;
    expect(names(), ['side', 'sideSubagent']);
    side.pane.value = 'sw';
    expect(names(), ['side', 'sideWorkflow']);
    // The chat's own pane keeps its slot, and the browser its place.
    c.pane.value = 'a';
    expect(names(), ['side', 'sideWorkflow', 'subagent']);
    expect(names(browser: true), ['side', 'sideWorkflow', 'browser']);
    c.pane.value = null;
    c.openBrowserTab('http://localhost:3000');
    expect(names(), ['side', 'sideWorkflow', 'browser']);
    // A side chat's task doesn't take the browser's place.
    expect(c.browser.shown.value, isNotNull);
    // Hidden, or its chat archived, it goes with the side chat.
    c.sideHidden.value = true;
    expect(names(), ['browser']);
    c
      ..sideHidden.value = false
      ..archived = true;
    expect(names(), ['browser']);
    c.archived = false;
    side.pane.value = null;
    expect(names(), ['side', 'browser']);
    // Where they'd lie over the transcript, the ones opened earliest give
    // way (`placedPanes`); a task opened in the side chat keeps the side
    // chat with it.
    List<String> narrow() => [
      for (final p in openPanes(c, d, room: 1000)) p.name,
    ];
    c.browser.shown.value = null;
    c.pane.value = 'a';
    side.pane.value = 'sw';
    expect(names(), ['side', 'sideWorkflow', 'subagent']);
    expect(narrow(), ['side', 'sideWorkflow']);
    // The chat's own opened last: the side chat gives way, its task's pane
    // with it.
    c.pane.value = null;
    c.pane.value = 'a';
    expect(narrow(), ['subagent']);
    side.pane.value = 'sa';
    expect(narrow(), ['side', 'sideSubagent']);
    // A browser tab shown is opened last too.
    c.openBrowserTab('http://localhost:3000');
    expect(narrow(), ['browser']);
    // Only the side chat and its task's pane, over the transcript: the
    // task's, opened last, shows.
    c.browser.shown.value = null;
    side.pane.value = 'sw';
    expect(
      [for (final p in openPanes(c, d, room: 700)) p.name],
      ['sideWorkflow'],
    );
    // With room for all, all show.
    c.openBrowserTab('http://localhost:3000');
    side.pane.value = 'sa';
    expect(
      [for (final p in openPanes(c, d, room: 1600)) p.name],
      ['side', 'sideSubagent', 'browser'],
    );
    // Each by a name of its own: both open, neither takes the other's width.
    expect({
      ChatPanes.subagent.name,
      ChatPanes.workflow.name,
      ChatPanes.sideSubagent.name,
      ChatPanes.sideWorkflow.name,
    }, hasLength(4));
    expect(
      ChatPanes.sideWorkflow.initial,
      greaterThan(ChatPanes.sideSubagent.initial),
    );
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("a subagent's card in the side chat opens its pane right of "
      "it, the side chat's; its × closes it", (tester) async {
    final (d, _, c, side) = await _app(tester);
    await _openSubagent(tester);
    expect(side.pane.value, 'sa');
    expect(c.pane.value, isNull);
    final pane = _subagent(side, 'sa');
    expect(pane, findsOne);
    expect(find.byType(SubagentPane), findsOne);
    expect(find.text('Read auth/redirect_test.go'), findsOne);
    final sideRect = tester.getRect(find.byType(SideChat));
    final paneRect = tester.getRect(pane);
    expect(paneRect.left, closeTo(sideRect.right, 2));
    expect(paneRect.width, closeTo(ChatPanes.sideSubagent.initial, 1));
    expectTextInside(tester, 1700);

    await tester.tap(_close(pane));
    await tester.pumpAndSettle();
    expect(side.pane.value, isNull);
    expect(find.byType(SubagentPane), findsNothing);
    expect(find.byType(SideChat), findsOne);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("a workflow's card in the side chat opens its tree right of it, "
      "asking for the side chat's run", (tester) async {
    final (d, fake, c, side) = await _app(tester);
    await _openWorkflow(tester);
    expect(side.pane.value, 'sw');
    final pane = _workflow(side, 'sw');
    expect(pane, findsOne);
    final paneRect = tester.getRect(pane);
    expect(
      paneRect.left,
      closeTo(tester.getRect(find.byType(SideChat)).right, 2),
    );
    expect(paneRect.width, closeTo(ChatPanes.sideWorkflow.initial, 1));
    final asked = fake.calls.whereType<GetWorkflowRequest>().toList();
    expect(asked, isNotEmpty);
    expect(asked.every((r) => r.chatId == 's' && r.callId == 'sw'), isTrue);

    await tester.tap(_close(pane));
    await tester.pumpAndSettle();
    expect(side.pane.value, isNull);
    expect(find.byType(WorkflowPane), findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("the chat's own pane stays its own, both open at once", (
    tester,
  ) async {
    final (d, _, c, side) = await _app(tester);
    c.pane.value = 'a';
    await tester.pumpAndSettle();
    await _openWorkflow(tester);
    expect(c.pane.value, 'a');
    expect(side.pane.value, 'sw');
    final own = _subagent(c, 'a');
    final sides = _workflow(side, 'sw');
    expect(own, findsOne);
    expect(sides, findsOne);
    // Transcript, side chat, its task, the chat's task.
    final sideRect = tester.getRect(find.byType(SideChat));
    expect(tester.getRect(sides).left, closeTo(sideRect.right, 2));
    expect(tester.getRect(own).left, closeTo(tester.getRect(sides).right, 2));
    expect(tester.getRect(own).right, closeTo(_area(tester).right, 2));

    // Each × closes its own.
    await tester.tap(_close(own));
    await tester.pumpAndSettle();
    expect(c.pane.value, isNull);
    expect(sides, findsOne);
    c.pane.value = 'a';
    await tester.pumpAndSettle();
    await tester.tap(_close(sides));
    await tester.pumpAndSettle();
    expect(side.pane.value, isNull);
    expect(_subagent(c, 'a'), findsOne);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('its pane goes with the side chat hidden, and is back as it '
      'shows; with the side chat gone or replaced, it goes', (tester) async {
    final (d, _, c, side) = await _app(tester);
    await _openSubagent(tester);
    expect(_subagent(side, 'sa'), findsOne);

    await tester.tap(_inSide(find.byIcon(Icons.remove)));
    await tester.pumpAndSettle();
    expect(find.byType(SideChat), findsNothing);
    expect(find.byType(SubagentPane), findsNothing);
    await tester.tap(find.byType(SideChip));
    await tester.pumpAndSettle();
    expect(_subagent(side, 'sa'), findsOne);

    // The chat's side chat set to none, as its ×, Keep as chat and
    // archiving its chat leave it.
    c.side.value = null;
    await tester.pumpAndSettle();
    expect(find.byType(SubagentPane), findsNothing);
    // Another side chat shows its own, none open.
    c.side.value = ChatState('s2', '/Users/me/nushi')..loaded = true;
    await tester.pumpAndSettle();
    expect(find.byType(SideChat), findsOne);
    expect(find.byType(SubagentPane), findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('narrowed, the widest gives first, the transcript keeping its '
      'least; narrower, the side chat gives way', (tester) async {
    final (d, _, c, side) = await _app(tester, width: 1100);
    await _openWorkflow(tester);
    final area = _area(tester);
    final sideRect = tester.getRect(find.byType(SideChat));
    final pane = tester.getRect(_workflow(side, 'sw'));
    expect(pane.left, closeTo(sideRect.right, 2));
    expect(pane.right, closeTo(area.right, 2));
    // The area (1100 less the window's margins) less 380 and 420 leaves
    // under the 360 the transcript keeps beside a wide pane: the
    // workflow's, the wider, gives what's missing, the side chat nothing.
    expect(area.width - 380 - 420, lessThan(ChatView.leastBesideWide));
    expect(sideRect.width, closeTo(ChatPanes.side.initial, 1));
    expect(pane.width, closeTo(area.width - ChatView.leastBesideWide - 380, 1));
    expectTextInside(tester, 1100);

    viewport(tester, const Size(800, 900));
    await tester.pumpAndSettle();
    // 300 + 280 at their least leave less than 360: the side chat, opened
    // first, gives way, and the workflow's pane is beside the transcript.
    expect(find.byType(SideChat), findsNothing);
    final alone = tester.getRect(_workflow(side, 'sw'));
    expect(alone.right, closeTo(_area(tester).right, 2));
    expect(
      alone.left - _area(tester).left,
      greaterThanOrEqualTo(ChatView.leastBesideWide - 1),
    );
    await closeView(tester, d);
  }, variant: onMac);

  for (final width in [720.0, 830.0]) {
    testWidgets('in a ${width.round()} window, the side chat with its task '
        "and the chat's own task, the one opened last shows, and nothing "
        'overflows', (tester) async {
      final (d, _, c, side) = await _app(tester, width: width);
      await _openWorkflow(tester);
      // The side chat and its workflow need 580 beside the transcript's
      // 360: the side chat, opened first, gives way, still open.
      final pane = _workflow(side, 'sw');
      expect(pane, findsOne);
      expect(find.byType(SideChat), findsNothing);
      // Its chip says so, where the pane over the header leaves it room.
      expect(sideChipShows(c), isTrue);
      expect(c.side.value, side);
      // The chat's own task: it shows, the side chat's gives way.
      c.openPane('a');
      await tester.pumpAndSettle();
      expect(_subagent(c, 'a'), findsOne);
      expect(find.byType(WorkflowPane), findsNothing);
      expect(side.pane.value, 'sw');
      // The chat menu's Show the side chat (its chip, where the header has
      // room): it shows with what fits beside it.
      await tester.tap(find.byTooltip('Chat menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show the side chat'));
      await tester.pumpAndSettle();
      expect(find.byType(SideChat), findsOne);
      expect(find.byType(SubagentPane), findsNothing);
      expect(c.pane.value, 'a');
      // Widened, all show.
      viewport(tester, const Size(1700, 900));
      await tester.pumpAndSettle();
      expect(_subagent(c, 'a'), findsOne);
      expect(pane, findsOne);
      expect(find.byType(SideChat), findsOne);
      await closeView(tester, d);
    }, variant: onMac);
  }

  for (final width in [1700.0, 1100.0]) {
    final w = width > 1400 ? 'wide' : 'narrow';
    renderTest('renders: the side chat with its pane open, $w', (tester) async {
      final (d, _, c, side) = await _app(
        tester,
        width: width,
        brightness: Brightness.light,
      );
      await _openWorkflow(tester);
      await render(tester, find.byType(NushiApp), 'side-workflow-$w');
      side.pane.value = 'sa';
      await tester.pumpAndSettle();
      await render(tester, find.byType(NushiApp), 'side-subagent-$w');
      c.pane.value = 'a';
      await tester.pumpAndSettle();
      await render(tester, find.byType(NushiApp), 'side-and-own-$w');
      await closeView(tester, d);
    }, variant: onMac);
  }
}
