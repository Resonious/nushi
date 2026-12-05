import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/drawn.dart';
import 'package:nushi/motion/spinner.dart';
import 'package:nushi/tasks/background_commands.dart';
import 'package:nushi/tasks/subagents.dart';

import 'fake_daemon.dart';
import 'harness.dart';

Widget _app(Widget child, {bool still = false}) => themed(child, still: still);

SubagentRun _run(String state) => (
  call: Item(
    id: 'a',
    kind: ItemKind.ITEM_KIND_TOOL_CALL,
    agent: 'Explore',
    title: 'find the scroll handling',
    status: state == 'running' ? 'in_progress' : 'completed',
    subagent: Subagent(state: state),
  ),
  items: <Item>[],
);

/// How far the check is drawn, or null without one.
double? _drawn(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((p) => p.painter)
    .whereType<CheckPainter>()
    .firstOrNull
    ?.drawn;

void main() {
  setUpAll(loadFonts);

  testWidgets('a running subagent shines, with no spinner; as it finishes '
      'its check draws itself', (tester) async {
    final chat = ChatState('c', '/x');
    await tester.pumpWidget(_app(SubagentLine(_run('running'), chat)));
    expect(find.byType(Spinner), findsNothing);
    expect(find.byType(ShaderMask), findsOneWidget);
    expect(_drawn(tester), isNull);

    await tester.pumpWidget(_app(SubagentLine(_run('done'), chat)));
    expect(find.byType(ShaderMask), findsNothing);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_drawn(tester), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(_drawn(tester), 1);
  });

  testWidgets('one done before shows its check whole; Reduce Motion too; a '
      'failed one its red mark', (tester) async {
    final chat = ChatState('c', '/x');
    await tester.pumpWidget(_app(SubagentLine(_run('done'), chat)));
    expect(_drawn(tester), 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _app(SubagentLine(_run('running'), chat), still: true),
    );
    expect(find.byType(ShaderMask), findsNothing);
    await tester.pumpWidget(
      _app(SubagentLine(_run('done'), chat), still: true),
    );
    expect(_drawn(tester), 1);

    await tester.pumpWidget(_app(SubagentLine(_run('failed'), chat)));
    expect(find.byIcon(Icons.error_outline), findsWidgets);
  });

  testWidgets("a background command's words shine while it runs, and its "
      'check draws as it ends', (tester) async {
    Item command(String state) => Item(
      id: 's',
      kind: ItemKind.ITEM_KIND_TOOL_CALL,
      title: 'go test ./...',
      backgroundCommand: BackgroundCommand(state: state),
    );
    Widget row(Item it) => Builder(
      builder: (context) => Row(
        children: [
          Expanded(child: commandStateText(context, it, const TextStyle())),
          TaskMark(it.backgroundCommand.state),
        ],
      ),
    );
    await tester.pumpWidget(_app(row(command('running'))));
    expect(find.byType(ShaderMask), findsOneWidget);
    expect(find.byType(Spinner), findsNothing);
    await tester.pumpWidget(_app(row(command('done'))));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_drawn(tester), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(_drawn(tester), 1);
  });
}
