import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/status.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/motion/drawn.dart';
import 'package:nushi/tasks/workflow_card.dart';
import 'package:nushi/tasks/workflow_pane.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';
import 'workflow_card_test.dart' show workflowCall;
import 'workflow_pane_test.dart' show workflowFake;

// A stalled run (ADR 0127) ends its card and its pane's head in the warning
// mark in the needs ink, as its "no activity" is and as its Worktrees row
// does (worktree_marks_test.dart), in the mark's own room, so nothing
// beside it moves. Made-up runs.

/// The warning marks' colours under [of].
List<Color?> _warnings(WidgetTester tester, Finder of) => [
  for (final i in tester.widgetList<Icon>(
    find.descendant(of: of, matching: find.byIcon(Icons.warning_rounded)),
  ))
    i.color,
];

void main() {
  setUpAll(loadFonts);

  testWidgets("a stalled run's card ends in the warning mark, where a "
      "running one's has none, and its pane button doesn't move", (
    tester,
  ) async {
    viewport(tester, const Size(640, 140));
    Future<Rect> show({required bool stalled}) async {
      await tester.pumpWidget(
        themed(
          Align(
            alignment: Alignment.topCenter,
            child: WorkflowCard(
              workflowCall('running', stalled: stalled),
              ChatState('c', '/x'),
              still: true,
            ),
          ),
        ),
      );
      return tester.getRect(find.byTooltip('Open its agents'));
    }

    final quiet = await show(stalled: true);
    final card = find.byType(WorkflowCard);
    final t = NushiTheme.of(tester.element(card)).t;
    expect(_warnings(tester, card), [t.needs]);
    expect(
      tester.getSize(
        find.descendant(of: card, matching: find.byType(TaskMark)),
      ),
      const Size.square(TaskMark.size),
    );
    final running = await show(stalled: false);
    expect(_warnings(tester, card), isEmpty);
    expect(running, quiet);
  });

  testWidgets("a stalled run's pane ends its head in the warning mark", (
    tester,
  ) async {
    viewport(tester, const Size(420, 720));
    final chat = ChatState('c', '/x')
      ..agent = 'claude'
      ..loaded = true
      ..items.add(workflowCall('running', stalled: true));
    final d = await workflowFake().connect(tester);
    await tester.pumpWidget(
      themed(WorkflowPane(chat: chat, daemon: d, id: 'wf', onClose: () {})),
    );
    await tester.pump();
    await tester.pump();
    final pane = find.byType(WorkflowPane);
    final t = NushiTheme.of(tester.element(pane)).t;
    expect(_warnings(tester, pane), [t.needs]);
    expect(find.byType(RunningDot), findsWidgets); // its agents still run
    await closeView(tester, d);
  });
}
