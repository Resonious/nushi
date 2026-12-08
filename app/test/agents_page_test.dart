import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/agents/agents_page.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/settings/settings_view.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'settings_harness.dart';

/// Claude ready but not signed in, Codex and Ante ready, oh-my-pi
/// missing, PiG ready. Claude and Codex run through Nushi's Go agents, so
/// neither has anything to set up (ADR 0066, 0142).
final _found = [
  Agent(
    name: 'claude',
    title: 'Claude',
    path: '/opt/homebrew/bin/claude',
    version: '2.1.310',
    signedIn: 'no',
    ready: true,
  ),
  Agent(
    name: 'codex',
    title: 'Codex',
    path: '/opt/homebrew/bin/codex',
    version: '0.172.0',
    ready: true,
  ),
  Agent(
    name: 'ante',
    title: 'Ante',
    path: '/Users/me/.ante/bin/ante',
    version: '0.2.14',
    ready: true,
  ),
  Agent(name: 'omp', title: 'oh-my-pi', problem: 'Not installed'),
  Agent(
    name: 'pig',
    title: 'PiG',
    path: '/Users/me/.local/bin/pig',
    version: '0.5.3',
    ready: true,
  ),
];

Future<(FakeDaemon, Daemon)> _settings(
  WidgetTester tester, {
  Tokens tokens = Tokens.dark,
  String? agent,
  ShellEnvironment? environment,
  Size size = const Size(1000, 760),
}) async {
  final fake = FakeDaemon([])
    ..agents = _found
    ..environment = environment;
  final d = await fake.connect(tester);
  await pumpSettings(
    tester,
    d,
    SettingsSection.agents,
    tokens: tokens,
    agent: agent,
    size: size,
  );
  return (fake, d);
}

void main() {
  setUpAll(loadFonts);

  testWidgets('each agent as found, and whether a chat can start it', (
    tester,
  ) async {
    final (_, d) = await _settings(tester);
    expect(find.text('2.1.310, /opt/homebrew/bin/claude'), findsOneWidget);
    expect(find.text('0.172.0, /opt/homebrew/bin/codex'), findsOneWidget);
    expect(find.text('Not signed in'), findsOneWidget);
    // Claude, Codex, Ante, PiG; nothing to set up, update or remove.
    expect(find.text('Ready'), findsNWidgets(4));
    for (final gone in ['Set up', 'Remove', 'Run Codex without Node']) {
      expect(find.text(gone), findsNothing);
    }
    expect(find.textContaining('Update'), findsNothing);
    expect(find.textContaining('Adapter'), findsNothing);
    expect(find.text('0.5.3, /Users/me/.local/bin/pig'), findsOneWidget);
    expect(find.text('Not installed'), findsOneWidget);
    d.dispose();
  });

  testWidgets("the shell's environment: when it was read, and Reload", (
    tester,
  ) async {
    final (fake, d) = await _settings(
      tester,
      environment: ShellEnvironment(
        shell: '/opt/homebrew/bin/fish',
        readUnixMs: Int64(
          fixtureNow
              .subtract(const Duration(minutes: 3))
              .millisecondsSinceEpoch,
        ),
      ),
    );
    expect(
      find.text("Agents start with fish's environment, read 3m ago."),
      findsOneWidget,
    );
    expect(
      fake.calls.whereType<ListAgentsRequest>().last.refreshEnvironment,
      isTrue,
    );
    await tester.tap(find.text('Reload'));
    await tester.pumpAndSettle();
    final asked = fake.calls.whereType<ListAgentsRequest>().last;
    expect(asked.reloadEnvironment, isTrue);
    d.dispose();
  });

  for (final (name, tokens) in [
    ('dark', Tokens.dark),
    ('light', Tokens.light),
  ]) {
    // The shell didn't answer in time: said quietly, under the agents.
    testWidgets("the page, the shell's environment not read ($name)", (
      tester,
    ) async {
      final (_, d) = await _settings(
        tester,
        tokens: tokens,
        environment: ShellEnvironment(
          shell: '/opt/homebrew/bin/fish',
          readUnixMs: Int64(fixtureNow.millisecondsSinceEpoch),
          problem: 'fish took over 5s',
        ),
      );
      expect(
        find.text("Couldn't read your shell's environment: fish took over 5s."),
        findsOneWidget,
      );
      await expectLater(
        find.byType(SettingsView),
        matchesGoldenFile('goldens/agents_env_problem_$name.png'),
      );
      d.dispose();
    });

    // Every agent as found, nothing to set up, in a wide window and a
    // narrow one.
    for (final (size, sizeName) in [
      (const Size(1700, 900), 'wide'),
      (const Size(720, 760), 'narrow'),
    ]) {
      testWidgets('the page, $sizeName ($name)', (tester) async {
        final (_, d) = await _settings(tester, tokens: tokens, size: size);
        final claude = tester.getRect(find.byType(AgentRow).first);
        // Ready is a pill now, as every state in Settings: its edge at
        // the row's, where the actions end.
        final ready = tester.getRect(
          find.widgetWithText(NotePill, 'Ready').first,
        );
        expect(ready.right, closeTo(claude.right - 14, 1));
        expect(ready.top, lessThan(claude.center.dy)); // Claude's own row
        final codex = tester.getRect(find.byType(AgentRow).at(1));
        expect(
          tester.getRect(find.widgetWithText(NotePill, 'Ready').at(1)).right,
          closeTo(codex.right - 14, 1),
        );
        expectTextInside(tester, size.width);
        await render(
          tester,
          find.byType(SettingsView),
          'agents_${sizeName}_$name',
        );
        await expectLater(
          find.byType(SettingsView),
          matchesGoldenFile('goldens/agents_${sizeName}_$name.png'),
        );
        d.dispose();
      });
    }

    // A chat that couldn't start Codex sent you here: its row stands out.
    testWidgets('the page, an agent marked ($name)', (tester) async {
      final (_, d) = await _settings(tester, tokens: tokens, agent: 'codex');
      await expectLater(
        find.byType(SettingsView),
        matchesGoldenFile('goldens/agents_marked_$name.png'),
      );
      d.dispose();
    });
  }
}
