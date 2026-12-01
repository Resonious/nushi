import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls.dart' show NotePill, NoteTone;
import 'package:nushi/disclosure.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/mcp.dart';
import 'package:nushi/mcp_agent.dart';
import 'package:nushi/mcp_servers.dart';
import 'package:nushi/settings.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';
import 'mcp_agents_fixtures.dart';

// Settings › MCP servers with several agents: each a part with its own
// header, which folds; renders in mcp_agents_renders_test.dart.
void main() {
  setUpAll(loadFonts);

  /// The pill saying [words], if one does.
  NotePill pill(WidgetTester tester, String words) =>
      tester.widget<NotePill>(find.widgetWithText(NotePill, words));

  testWidgets('a header folds and unfolds its agent’s groups, and the page '
      'remembers it', (tester) async {
    final (_, d) = await threeAgents(tester);
    await mcpPage(tester, d);
    expect(find.text('notes-index'), findsOneWidget);
    expect(find.text('2 servers'), findsNWidgets(3));
    await tester.tap(find.text('Ante'));
    await tester.pumpAndSettle();
    expect(find.text('notes-index'), findsNothing);
    expect(find.text('example-gateway'), findsOneWidget); // Claude's open
    expect(find.text('search'), findsOneWidget); // PiG's open
    expect(find.text('2 servers'), findsNWidgets(3)); // the same, folded
    expect(mcpFolded.value, {'ante'});
    expect(readSaved()['mcpFolded'], ['ante']);
    await tester.tap(find.text('Ante'));
    await tester.pumpAndSettle();
    expect(find.text('notes-index'), findsOneWidget);
    expect(mcpFolded.value, isEmpty);
    await closeView(tester, d);
  });

  testWidgets('an agent folded before stays folded, the rest open', (
    tester,
  ) async {
    mcpFolded.value = {'pig'};
    final (_, d) = await threeAgents(tester);
    await mcpPage(tester, d);
    expect(find.text('search'), findsNothing);
    expect(find.text('lint'), findsNothing);
    expect(find.text('example-gateway'), findsOneWidget);
    expect(find.text('notes-index'), findsOneWidget);
    expect(find.text('PiG'), findsOneWidget); // its header stays
    await closeView(tester, d);
  });

  testWidgets('the header stays where it is as its agent folds and unfolds', (
    tester,
  ) async {
    final (_, d) = await threeAgents(tester);
    await mcpPage(tester, d);
    for (final agent in ['Claude', 'Ante', 'PiG']) {
      final name = find.text(agent);
      final chevron = find.descendant(
        of: find.ancestor(of: name, matching: find.byType(McpAgent)),
        matching: find.byType(TurnChevron),
      );
      final at = (tester.getTopLeft(name), tester.getCenter(chevron));
      await tester.tap(name);
      // Mid-fold, folded, mid-unfold and open again: never moved.
      await tester.pump(const Duration(milliseconds: 80));
      expect((tester.getTopLeft(name), tester.getCenter(chevron)), at);
      await tester.pumpAndSettle();
      expect((tester.getTopLeft(name), tester.getCenter(chevron)), at);
      await tester.tap(name);
      await tester.pump(const Duration(milliseconds: 80));
      expect((tester.getTopLeft(name), tester.getCenter(chevron)), at);
      await tester.pumpAndSettle();
      expect((tester.getTopLeft(name), tester.getCenter(chevron)), at);
    }
    await closeView(tester, d);
  });

  for (final still in [false, true]) {
    testWidgets('scrolled to the page’s end, a header stays where it is as its '
        'agent folds and unfolds${still ? ', with Reduce Motion' : ''}', (
      tester,
    ) async {
      final (_, d) = await threeAgents(tester);
      await mcpPage(tester, d, size: const Size(1000, 800), still: still);
      final scroll = mcpScroll(tester);
      // The last agent's part, then one in the middle.
      for (final agent in ['PiG', 'Ante']) {
        scroll.jumpTo(scroll.maxScrollExtent);
        await tester.pump();
        expect(scroll.pixels, greaterThan(0));
        final name = find.text(agent);
        final at = tester.getTopLeft(name);
        // Through the motion and at rest: never moved.
        Future<void> stays() async {
          for (var i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 60));
            expect(tester.getTopLeft(name), at);
          }
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(name), at);
        }

        await tester.tap(name); // folds
        await stays();
        await tester.tap(name); // unfolds
        await stays();
      }
      await closeView(tester, d);
    });
  }

  testWidgets('the room a fold leaves at the page’s end goes as the page '
      'scrolls up', (tester) async {
    final (_, d) = await threeAgents(tester);
    await mcpPage(tester, d, size: const Size(1000, 800));
    final scroll = mcpScroll(tester);
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pump();
    final held = scroll.maxScrollExtent;
    await tester.tap(find.text('PiG'));
    await tester.pumpAndSettle();
    expect(scroll.maxScrollExtent, held); // the room kept
    // Scrolled up a little, the page can't go back down into the room.
    scroll.jumpTo(held - 50);
    await tester.pumpAndSettle();
    expect(scroll.maxScrollExtent, held - 50);
    // Scrolled to the top and back to the end, no room is left under the
    // last part: the page's own end.
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    final end = tester.getBottomLeft(find.byType(McpAgent).last).dy;
    final bottom = tester.getBottomLeft(find.byType(CustomScrollView)).dy;
    expect(bottom - end, 28); // the page's own padding at its end
    await closeView(tester, d);
  });

  testWidgets('a folded agent with a failed server says so in its header', (
    tester,
  ) async {
    mcpFolded.value = {'ante'};
    final (_, d) = await threeAgents(tester, ante: anteFailed);
    await mcpPage(tester, d);
    expect(find.text('web-fetch'), findsNothing);
    expect(find.text('Failed to connect'), findsNothing);
    expect(pill(tester, '1 failed').tone, NoteTone.crashed);
    // Folded or not, the header says the same.
    await tester.tap(find.text('Ante'));
    await tester.pumpAndSettle();
    expect(find.text('Failed to connect'), findsOneWidget);
    expect(pill(tester, '1 failed').tone, NoteTone.crashed);
    await closeView(tester, d);
  });

  testWidgets('a failed check: its line in the agent’s part, and a pill in the '
      'header folded or not', (tester) async {
    final (_, d) = await threeAgents(
      tester,
      claude: claudeLogins,
      claudeError: 'claude mcp list: exit status 1',
    );
    await mcpPage(tester, d);
    expect(find.text('claude mcp list: exit status 1'), findsOneWidget);
    expect(pill(tester, 'Couldn’t check').tone, NoteTone.crashed);
    expect(pill(tester, '2 need login').tone, NoteTone.needs);
    expect(find.text('4 servers'), findsOneWidget);
    await tester.tap(find.text('Claude'));
    await tester.pumpAndSettle();
    expect(find.text('claude mcp list: exit status 1'), findsNothing);
    expect(pill(tester, 'Couldn’t check').tone, NoteTone.crashed);
    expect(pill(tester, '2 need login').tone, NoteTone.needs);
    await closeView(tester, d);
  });

  testWidgets('the summary’s words', (tester) async {
    McpServer server(
      String state, {
      bool off = false,
      bool untrusted = false,
    }) => McpServer(
      name: 'example-$state',
      scope: 'user',
      state: state,
      off: off,
      untrusted: untrusted,
    );
    final (_, d) = await threeAgents(tester);
    await tester.pumpAndSettle();
    final list = McpServers.of(d, '/Users/me/words', agent: 'claude');
    await tester.pumpAndSettle();
    String words(List<McpServer> servers, {String error = ''}) {
      list
        ..servers = servers
        ..error = error;
      final s = McpSummary.of(list)!;
      return [
        s.countWords,
        for (final (p, _) in s.problems) p,
      ].nonNulls.join(', ');
    }

    expect(words([]), 'None');
    expect(words([server('connected')]), '1 server');
    expect(
      words([server('connected'), server('failed')]),
      '2 servers, 1 failed',
    );
    expect(words([server('needs_auth')]), '1 server, 1 needs login');
    expect(
      words([server('needs_auth'), server('needs_auth'), server('failed')]),
      '3 servers, 1 failed, 2 need login',
    );
    // Off or in a folder not trusted, a server isn't a problem.
    expect(
      words([server('failed', off: true), server('', untrusted: true)]),
      '2 servers',
    );
    expect(words([], error: 'boom'), 'Couldn’t check');
    expect(
      words([server('unknown')], error: 'boom'),
      '1 server, Couldn’t check',
    );
    // Until the servers' states are known, nothing: a count could be wrong.
    list
      ..servers = [server('')]
      ..checking = true;
    expect(McpSummary.of(list), isNull);
    list.loaded = false;
    expect(McpSummary.of(list), isNull);
    list
      ..loaded = true
      ..checking = false;
    await closeView(tester, d);
  });

  testWidgets('one agent alone keeps its header, which doesn’t fold', (
    tester,
  ) async {
    mcpFolded.value = {'ante'}; // folded once beside others
    final (_, d) = await threeAgents(tester, only: {'ante'});
    await mcpPage(tester, d);
    expect(find.text('Ante'), findsOneWidget);
    expect(find.text('2 servers'), findsOneWidget);
    expect(find.byType(TurnChevron), findsNothing);
    expect(find.text('notes-index'), findsOneWidget);
    await tester.tap(find.text('Ante'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('notes-index'), findsOneWidget);
    await closeView(tester, d);
  });

  testWidgets('Add server and Check again reach every agent, folded or not', (
    tester,
  ) async {
    mcpFolded.value = {'ante', 'pig'};
    final (fake, d) = await threeAgents(tester);
    await mcpPage(tester, d);
    int asked(String agent) => fake.calls
        .whereType<ListMcpServersRequest>()
        .where((r) => r.agent == agent && r.checkHealth)
        .length;
    final before = [
      for (final a in ['claude', 'ante', 'pig']) asked(a),
    ];
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(
      [
        for (final a in ['claude', 'ante', 'pig']) asked(a),
      ],
      [for (final n in before) n + 1],
    );
    await tester.tap(find.text('Add server'));
    await tester.pumpAndSettle();
    expect(find.text('For Ante…'), findsOneWidget);
    await tester.tap(find.text('For PiG…'));
    await tester.pumpAndSettle();
    expect(find.text('Add an MCP server for PiG'), findsOneWidget);
    await closeView(tester, d);
  });

  for (final tokens in [Tokens.dark, Tokens.light]) {
    testWidgets('golden, the agents’ headers, ${tokens.brightness.name}', (
      tester,
    ) async {
      mcpFolded.value = {'claude', 'ante', 'pig'};
      final (_, d) = await threeAgents(
        tester,
        claude: claudeLogins,
        claudeError: 'claude mcp list: exit status 1',
        ante: anteFailed,
      );
      await mcpPage(tester, d, size: const Size(760, 300), tokens: tokens);
      await expectLater(
        find.byType(McpView),
        matchesGoldenFile('goldens/mcp_agents_${tokens.brightness.name}.png'),
      );
      await closeView(tester, d);
    });
  }
}
