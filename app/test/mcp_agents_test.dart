import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/agents/mcp/mcp.dart';
import 'package:nushi/agents/mcp/mcp_agent.dart';
import 'package:nushi/agents/mcp/mcp_servers.dart';
import 'package:nushi/agents/mcp/mcp_summary.dart';
import 'package:nushi/controls/controls.dart' show NotePill, NoteTone, Tap;
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/disclosure.dart';
import 'package:nushi/settings/settings.dart';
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

  testWidgets('a folded agent says what waits for approval and a folder not '
      'trusted in its header, in the rows’ words', (tester) async {
    mcpFolded.value = {'claude', 'pig'};
    final (_, d) = await threeAgents(
      tester,
      claude: () => [
        ...claudeServers(),
        ...claudeEveryState().where((s) => s.state == 'pending'),
      ],
      pig: pigUntrusted,
      pigTrusted: false,
    );
    await mcpPage(tester, d, size: const Size(1700, 1400));
    expect(find.text('lantern-docs'), findsNothing);
    expect(find.text('lint'), findsNothing);
    expect(pill(tester, '1 waiting for approval').tone, NoteTone.needs);
    expect(find.text('Folder not trusted'), findsNWidgets(2)); // both
    for (final p in tester.widgetList<NotePill>(
      find.widgetWithText(NotePill, 'Folder not trusted'),
    )) {
      expect(p.tone, NoteTone.needs);
    }
    // Open, each row says the same words as its pill.
    await tester.tap(find.text('Claude'));
    await tester.tap(find.text('PiG'));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for approval'), findsOneWidget);
    expect(find.text('Approved, folder not trusted'), findsOneWidget);
    expect(find.text('Folder not trusted'), findsNWidgets(3)); // + lint's row
    await closeView(tester, d);
  });

  testWidgets('every pill at once: shown in order, and on a line too narrow '
      'the count gives way, then the last pills into one saying how many '
      'more', (tester) async {
    // All folded: the headers alone (a server's row has its own narrowing).
    mcpFolded.value = {'claude', 'ante', 'pig'};
    final (_, d) = await threeAgents(
      tester,
      claude: claudeEveryState,
      claudeError: 'claude mcp list: exit status 1',
    );
    const all = [
      'Couldn’t check',
      '1 failed',
      '2 need login',
      '1 waiting for approval',
      'Folder not trusted',
    ];
    final claude = find.ancestor(
      of: find.text('Claude'),
      matching: find.byType(Tap),
    );
    final seen = <String>{};
    // From wide to the Settings modal's page in a 720 window, and narrower.
    for (var width = 1700.0; width >= 400; width -= 30) {
      await mcpPage(tester, d, size: Size(width, 900));
      expect(tester.takeException(), isNull);
      final row = tester.getRect(claude);
      final name = tester.getRect(find.text('Claude'));
      final shown = [
        for (final e
            in find
                .descendant(of: claude, matching: find.byType(NotePill))
                .hitTestable()
                .evaluate())
          e.widget as NotePill,
      ];
      final pills = {for (final p in shown) p.label: p};
      final more = pills.keys.where((l) => l.endsWith(' more')).toList();
      final kept = all.where(pills.containsKey).toList();
      // The first problems in their order, the rest in one pill.
      expect(kept, all.take(kept.length), reason: '$width');
      final k = all.length - kept.length;
      expect(more, k == 0 ? isEmpty : ['$k more'], reason: '$width');
      if (k > 0) {
        final p = pills['$k more']!;
        expect(p.tip, all.skip(kept.length).join(', '));
        expect(p.tone, all.length - k < 2 ? NoteTone.crashed : NoteTone.needs);
      }
      // The count only with every pill (the page is at most 740 wide, so
      // with all five it never is); all on the header's one line, after
      // the whole name.
      final count = find
          .descendant(of: claude, matching: find.text('7 servers'))
          .hitTestable();
      if (count.evaluate().isNotEmpty) expect(k, 0, reason: '$width');
      for (final label in pills.keys) {
        final r = tester.getRect(
          find
              .descendant(
                of: claude,
                matching: find.widgetWithText(NotePill, label),
              )
              .hitTestable(),
        );
        expect(r.left, greaterThan(name.right), reason: '$width $label');
        expect(r.right, lessThanOrEqualTo(row.right), reason: '$width $label');
        expect(r.center.dy, closeTo(row.center.dy, 0.5));
      }
      seen.add(more.isEmpty ? 'all' : more.single);
    }
    // Wide, everything; narrowed, fewer pills at a time.
    expect(seen, containsAll(['all', '1 more', '2 more', '3 more']));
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
      bool approved = false,
    }) => McpServer(
      name: 'example-$state',
      scope: 'user',
      state: state,
      off: off,
      untrusted: untrusted,
      approved: approved,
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
    // Off, a server isn't a problem, unless it says its folder isn't
    // trusted, as its row does.
    expect(
      words([server('failed', off: true), server('pending', off: true)]),
      '2 servers',
    );
    // Waiting for approval, each; a folder not trusted once, without a
    // count, whether PiG's or Claude's approved.
    expect(words([server('pending')]), '1 server, 1 waiting for approval');
    expect(
      words([server('pending'), server('pending')]),
      '2 servers, 2 waiting for approval',
    );
    expect(
      words([server('', untrusted: true)]),
      '1 server, Folder not trusted',
    );
    expect(
      words([server('failed', untrusted: true, off: true)]),
      '1 server, Folder not trusted',
    );
    expect(
      words([server('pending', approved: true), server('', untrusted: true)]),
      '2 servers, Folder not trusted',
    );
    // All together, from what failed to the folder's trust.
    expect(
      words([
        server('failed'),
        server('needs_auth'),
        server('needs_auth'),
        server('pending'),
        server('pending', approved: true),
      ], error: 'boom'),
      '5 servers, Couldn’t check, 1 failed, 2 need login, '
      '1 waiting for approval, Folder not trusted',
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
