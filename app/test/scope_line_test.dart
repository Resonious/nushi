import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/agents/agent_mark.dart';
import 'package:nushi/agents/scope_line.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show Chat;

import 'fake_daemon.dart';
import 'harness.dart';

const _folder = '/Users/me/Developer/clients/fernwood/tide-ledger';

void main() {
  setUpAll(loadFonts);

  testWidgets('the agent and the folder are filled fields with the agent’s '
      'mark; Tab reaches each and Enter opens its menu', (tester) async {
    final fake = FakeDaemon([chat('a', 'claude', 'Tide', folder: _folder)]);
    final d = await fake.connect(tester);
    String? picked;
    viewport(tester, const Size(800, 400));
    await tester.pumpWidget(
      themed(
        ScopeLine(
          daemon: d,
          folder: _folder,
          onFolder: (_) {},
          agent: 'claude',
          onAgent: (a) => picked = a,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final fields = find.byType(MenuField);
    expect(fields, findsNWidgets(2));
    expect(
      find.descendant(of: fields.first, matching: find.byType(AgentMark)),
      findsOneWidget,
    );
    expect(find.text('For'), findsOneWidget);
    expect(find.text('in'), findsOneWidget);
    expect(find.text('tide-ledger'), findsOneWidget);
    // As high as a field, not a caption.
    expect(
      tester.getSize(fields.first).height,
      tester.getSize(fields.last).height,
    );
    expect(tester.getSize(fields.first).height, greaterThanOrEqualTo(26));

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Codex').last);
    await tester.pumpAndSettle();
    expect(picked, 'codex');

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.text('Choose folder…'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    d.dispose();
  });

  testWidgets('short of room, the folder goes under the agent and its path '
      'is cut in the middle, nothing overflowing', (tester) async {
    final fake = FakeDaemon([chat('a', 'claude', 'Tide', folder: _folder)]);
    final d = await fake.connect(tester);
    viewport(tester, const Size(300, 300));
    await tester.pumpWidget(
      themed(
        ScopeLine(
          daemon: d,
          folder: _folder,
          onFolder: (_) {},
          agent: 'claude',
          onAgent: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final fields = find.byType(MenuField);
    expect(
      tester.getTopLeft(fields.last).dy,
      greaterThan(tester.getBottomLeft(fields.first).dy),
    );
    expect(find.text('tide-ledger'), findsOneWidget);
    expect(find.textContaining('…'), findsOneWidget);
    expect(tester.getRect(fields.last).right, lessThanOrEqualTo(300));
    // "In" starts its line; both fields start at one x.
    expect(find.text('In'), findsOneWidget);
    expect(find.text('in'), findsNothing);
    expect(
      tester.getTopLeft(fields.first).dx,
      tester.getTopLeft(fields.last).dx,
    );
    d.dispose();
  });

  Future<Daemon> line(
    WidgetTester tester,
    double width, {
    String folder = _folder,
    String? agent = 'claude',
    List<Chat>? chats,
  }) async {
    final fake = FakeDaemon(
      chats ?? [chat('a', 'claude', 'Tide', folder: folder)],
    );
    final d = await fake.connect(tester);
    viewport(tester, Size(width, 300));
    await tester.pumpWidget(
      themed(
        Align(
          alignment: Alignment.topLeft,
          child: ScopeLine(
            daemon: d,
            folder: folder,
            onFolder: (_) {},
            agent: agent,
            onAgent: agent == null ? null : (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return d;
  }

  const long = '/Users/me/Developer/work/clients/fernwood/services/api-gate';

  // 424: the pickers' room beside the search in a 676-wide Skills page.
  testWidgets('wide, a long folder stays on the agent’s line, its path '
      'cut, rather than going under it', (tester) async {
    final d = await line(tester, 424, folder: long);
    final fields = find.byType(MenuField);
    expect(
      tester.getTopLeft(fields.first).dy,
      tester.getTopLeft(fields.last).dy,
    );
    expect(find.text('in'), findsOneWidget);
    expect(find.textContaining('…'), findsOneWidget);
    expect(tester.getRect(fields.last).right, lessThanOrEqualTo(424));
    d.dispose();
  });

  testWidgets('the agent field is as wide as it measures itself', (
    tester,
  ) async {
    final d = await line(tester, 900);
    final field = find.byType(AgentMenuField);
    final measured = (tester.widget(field) as AgentMenuField).width(
      tester.element(field),
    );
    expect(tester.getSize(field).width, moreOrLessEquals(measured, epsilon: 1));
    d.dispose();
  });

  for (final width in [160.0, 220.0, 420.0]) {
    testWidgets('no agent (MCP servers), ${width.toInt()} wide: "In" and '
        'the folder on one line, nothing overflowing', (tester) async {
      final d = await line(tester, width, folder: long, agent: null);
      final field = find.byType(MenuField);
      expect(find.text('In'), findsOneWidget);
      expect(
        tester.getCenter(find.text('In')).dy,
        moreOrLessEquals(tester.getCenter(field).dy, epsilon: 1),
      );
      expect(tester.getRect(field).right, lessThanOrEqualTo(width));
      d.dispose();
    });
  }

  testWidgets('a long agent name in a narrow pane overflows nothing', (
    tester,
  ) async {
    final d = await line(tester, 220, agent: 'a-long-invented-agent-name-x');
    expect(find.text('In'), findsOneWidget);
    d.dispose();
  });

  for (final (name, folder, chats) in [
    ('the home folder', '/Users/me', null),
    ('the root folder', '/', null),
    (
      'a scratch folder',
      '/tmp/scratch-1',
      [
        chat('s', 'claude', 'Scratch', folder: '/tmp/scratch-1')
          ..scratch = true,
      ],
    ),
  ]) {
    testWidgets('$name, narrow and wide, overflows nothing', (tester) async {
      for (final width in [180.0, 800.0]) {
        final d = await line(tester, width, folder: folder, chats: chats);
        d.dispose();
      }
    });
  }

  testWidgets('a field is the same size open as closed', (tester) async {
    final d = await line(tester, 800);
    final fields = find.byType(MenuField);
    for (final i in [0, 1]) {
      final before = tester.getSize(fields.at(i));
      await tester.tap(fields.at(i));
      await tester.pumpAndSettle();
      expect(tester.getSize(fields.at(i)), before);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
    d.dispose();
  });

  for (final (name, count, shown) in [
    ('no recent folder', 0, 0),
    ('one recent folder', 1, 1),
    ('many recent folders', 12, 8),
  ]) {
    testWidgets('the folder menu with $name: $shown, then Choose folder…', (
      tester,
    ) async {
      final d = await line(
        tester,
        800,
        chats: [
          for (var i = 0; i < count; i++)
            chat(
              'c$i',
              'claude',
              'Chat $i',
              folder: '/Users/me/proj-$i',
              age: i,
            ),
        ],
      );
      await tester.tap(find.byType(MenuField).last);
      await tester.pumpAndSettle();
      expect(find.text('Choose folder…'), findsOneWidget);
      expect(find.textContaining('proj-'), findsNWidgets(shown));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      d.dispose();
    });
  }
}
