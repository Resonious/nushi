import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/sidebar/sidebar.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';

/// The newest chat is Codex's, so the dialog starts on Codex.
final List<Chat> _chats = [
  chat('a', 'claude', 'Older', age: 5),
  chat('b', 'codex', 'Newer', age: 1),
];

Future<(FakeDaemon, Daemon)> _sidebar(
  WidgetTester tester, {
  Tokens tokens = Tokens.dark,
}) async {
  final fake = FakeDaemon(_chats);
  final d = await fake.connect(tester);
  await tester.pumpWidget(
    themed(
      Row(
        children: [
          SizedBox(width: 260, child: Sidebar(daemon: d)),
          const Spacer(),
        ],
      ),
      tokens: tokens,
      banner: false,
    ),
  );
  return (fake, d);
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('New chat'));
  await tester.pumpAndSettle();
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Sessions a terminal started, the newest first.
ListAgentSessionsResponse _found(
  ListAgentSessionsRequest r,
) => switch (r.cursor) {
  '' => ListAgentSessionsResponse(
    canList: true,
    seesOpen: r.agent == 'claude',
    nextCursor: 'p2',
    sessions: [
      FoundSession(
        sessionId: 's1',
        title: 'Fix the flaky test',
        folder: '/Users/me/nushi',
        updatedUnixMs: Int64(
          fixtureNow
              .subtract(const Duration(minutes: 5))
              .millisecondsSinceEpoch,
        ),
        messages: 12,
        openIn: 'a terminal',
      ),
      FoundSession(
        sessionId: 's2',
        title: 'Rename the relay flags',
        folder: '/Users/me/relay',
        updatedUnixMs: Int64(
          fixtureNow.subtract(const Duration(hours: 3)).millisecondsSinceEpoch,
        ),
      ),
      FoundSession(
        sessionId: 's3',
        folder: '/Users/me/old',
        folderGone: true,
        updatedUnixMs: Int64(
          fixtureNow.subtract(const Duration(days: 4)).millisecondsSinceEpoch,
        ),
      ),
    ],
  ),
  _ => ListAgentSessionsResponse(
    canList: true,
    sessions: [FoundSession(sessionId: 's4', title: 'Older one')],
  ),
};

/// Claude installed but too old to run, oh-my-pi not installed.
List<Agent> _notAllReady() => [
  for (final a in readyAgents())
    switch (a.name) {
      'claude' =>
        a.deepCopy()
          ..ready = false
          ..problem = 'Needs 9.0.0 or newer',
      'omp' => Agent(name: 'omp', title: 'oh-my-pi', problem: 'Not installed'),
      _ => a,
    },
];

void main() {
  setUpAll(loadFonts);

  testWidgets('an agent that can’t run is dimmed, says why and goes to '
      'Settings; one not installed isn’t offered', (tester) async {
    final (fake, d) = await _sidebar(tester);
    fake.agents = _notAllReady();
    await _open(tester);
    expect(find.text('oh-my-pi'), findsNothing);
    expect(find.text('Needs 9.0.0 or newer'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.digit1); // Claude
    expect(fake.started, isEmpty);
    // Settings › Agents, over the window.
    expect(
      d.settingsOpen,
      isA<SettingsAt>().having(
        (p) => p.section,
        'section',
        SettingsSection.agents,
      ),
    );
    d.dispose();
  });

  testWidgets('with no agent ready, the empty pane says where to set one up', (
    tester,
  ) async {
    final fake = FakeDaemon([])
      ..agents = [for (final a in _notAllReady()) a.deepCopy()..ready = false];
    final d = await fake.connect(tester);
    await tester.pumpWidget(NushiApp(daemon: d));
    await tester.pumpAndSettle();
    expect(find.text('Start a chat'), findsNothing);
    await tester.tap(find.text('Settings › Agents'));
    await tester.pumpAndSettle();
    expect(find.text('Not installed'), findsWidgets);
    d.dispose();
  }, variant: onMac);

  testWidgets('the last agent is picked: Enter starts it at once', (
    tester,
  ) async {
    final (fake, d) = await _sidebar(tester);
    await _open(tester);
    expect(find.text('oh-my-pi'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(fake.started.single.agent, 'codex');
    expect(fake.started.single.folder, '');
    expect(find.text('oh-my-pi'), findsNothing); // closed
    d.dispose();
  });

  testWidgets('arrows move, a digit or a click starts, Esc cancels', (
    tester,
  ) async {
    final (fake, d) = await _sidebar(tester);
    await _open(tester);
    await _key(tester, LogicalKeyboardKey.arrowDown); // codex → ante
    await _key(tester, LogicalKeyboardKey.enter);
    expect(fake.started.last.agent, 'ante');

    await _open(tester);
    await _key(tester, LogicalKeyboardKey.arrowUp); // codex → claude
    await _key(tester, LogicalKeyboardKey.arrowUp); // wraps → freehand
    await _key(tester, LogicalKeyboardKey.enter);
    expect(fake.started.last.agent, 'freehand');

    await _open(tester);
    await _key(tester, LogicalKeyboardKey.digit1);
    expect(fake.started.last.agent, 'claude');

    await _open(tester);
    await tester.tap(find.text('oh-my-pi'));
    await tester.pumpAndSettle();
    expect(fake.started.last.agent, 'omp');

    await _open(tester);
    await _key(tester, LogicalKeyboardKey.escape);
    expect(find.text('oh-my-pi'), findsNothing);
    expect(fake.started, hasLength(4));
    d.dispose();
  });

  testWidgets('an agent that didn’t start shows dimmed, with why', (
    tester,
  ) async {
    final (fake, d) = await _sidebar(tester);
    fake
      ..startError =
          "couldn't start Codex: initialize: acp: the app-server quit: exit "
          'status 1 (-32603)'
      ..startWhy = 'the app-server quit: exit status 1';
    await _open(tester);
    await _key(tester, LogicalKeyboardKey.enter); // codex fails
    expect(find.textContaining("couldn't start Codex"), findsOneWidget);

    fake
      ..startError = null
      ..startWhy = null;
    await _open(tester);
    expect(find.text('the app-server quit: exit status 1'), findsOneWidget);
    // Not picked any more: Enter starts the first that didn't fail.
    await _key(tester, LogicalKeyboardKey.enter);
    expect(fake.started.last.agent, 'claude');

    // It can still be tried, and once it starts it's as before.
    await _open(tester);
    await _key(tester, LogicalKeyboardKey.digit2);
    expect(fake.started.last.agent, 'codex');
    await _open(tester);
    expect(find.text('the app-server quit: exit status 1'), findsNothing);
    d.dispose();
  });

  // The row of an agent that didn't start, looked at full size.
  for (final width in [1700.0, 720.0]) {
    testWidgets('a failed start’s why, ${width.round()} wide', (tester) async {
      viewport(tester, Size(width, 900));
      final (fake, d) = await _sidebar(tester);
      fake.agents = _notAllReady();
      const why = "it quit (exit 1: Error: Cannot find module 'ante-sdk')";
      d.cantStart['ante'] = why;
      await tester.tap(find.byTooltip('New chat here'));
      await tester.pumpAndSettle();
      expectTextInside(tester, width);
      await render(
        tester,
        find.byType(MaterialApp),
        'new_chat_why_${width.round()}',
      );
      // The whole why is readable: in the row, on a second line, and in
      // the row's tooltip.
      final shown = find.text(why);
      expect(shown, findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(shown).didExceedMaxLines,
        isFalse,
      );
      expect(find.byTooltip(why), findsOneWidget);
      d.dispose();
    });
  }

  testWidgets('an older daemon’s failed start shows its whole message', (
    tester,
  ) async {
    final (fake, d) = await _sidebar(tester);
    const said = "couldn't start Codex: initialize: acp: it broke (-32603)";
    fake.startError = said;
    await _open(tester);
    await _key(tester, LogicalKeyboardKey.enter); // codex fails
    fake.startError = null;
    await _open(tester);
    expect(d.cantStart['codex'], said);
    expect(
      find.descendant(of: find.byType(Dialog), matching: find.text(said)),
      findsOneWidget,
    );
    d.dispose();
  });

  testWidgets("a start that failed marks the agent by the daemon's reason "
      'alone', (tester) async {
    final fake = FakeDaemon([]);
    final d = await fake.connect(tester);
    Future<String?> start(String message, [String? reason]) async {
      d.cantStart.clear();
      fake.answer = (input) => input is StartChatRequest
          ? throw ConnectException(
              Code.failedPrecondition,
              message,
              metadata: reason == null
                  ? null
                  : (Headers()..add('nushi-reason', reason)),
            )
          : null;
      await expectLater(
        d.startChat('', 'codex'),
        throwsA(isA<ConnectException>()),
      );
      return d.cantStart['codex'];
    }

    expect(await start('it quit', 'agent_start'), 'it quit');
    expect(await start("couldn't start Codex: it quit"), isNull);
    expect(await start('"x" is not an absolute path to a folder'), isNull);
    expect(await start("couldn't start Codex: it quit", 'other'), isNull);
    d.dispose();
  });

  testWidgets('a folder’s + and its menu open the dialog for the folder', (
    tester,
  ) async {
    final (fake, d) = await _sidebar(tester);
    await tester.tap(find.byTooltip('New chat here'));
    await tester.pumpAndSettle();
    expect(find.text('New chat in nushi'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(fake.started.last.folder, '/Users/me/nushi');

    await tester.tap(find.text('nushi'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('New chat here').last);
    await tester.pumpAndSettle();
    expect(find.text('New chat in nushi'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.digit3);
    expect(fake.started.last.agent, 'ante');
    expect(fake.started.last.folder, '/Users/me/nushi');
    d.dispose();
  });

  testWidgets('⌘N opens it', (tester) async {
    final fake = FakeDaemon(_chats);
    final d = await fake.connect(tester);
    await tester.pumpWidget(NushiApp(daemon: d));
    await tester.pump();
    // Keys go where the focus is: somewhere in the window.
    Focus.of(tester.element(find.text('New chat').first)).requestFocus();
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyN, cmd: true, settle: false);
    expect(find.text('oh-my-pi'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(fake.started.single.agent, 'codex');
    d.dispose();
  }, variant: onMac);

  testWidgets('→ lists the agent’s sessions; Enter opens one there', (
    tester,
  ) async {
    final (fake, d) = await _sidebar(tester);
    fake.sessions = _found;
    await tester.tap(find.byTooltip('New chat here'));
    await tester.pumpAndSettle();
    // The highlighted agent's row offers its sessions; no other row does.
    expect(find.text('Sessions'), findsOneWidget);
    expect(
      find.descendant(
        of: find.ancestor(of: find.text('Codex'), matching: find.byType(Row)),
        matching: find.text('Sessions'),
      ),
      findsOneWidget,
    );
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('Codex sessions in nushi'), findsOneWidget);
    expect(fake.listed.single.agent, 'codex');
    expect(fake.listed.single.folder, '/Users/me/nushi');
    expect(find.text('Rename the relay flags'), findsOneWidget);
    // Codex can't tell a session open elsewhere: the list says so once.
    expect(find.textContaining('both will write'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(fake.opened.single.sessionId, 's2');
    expect(fake.opened.single.folder, '/Users/me/nushi');
    expect(fake.opened.single.title, 'Rename the relay flags');
    expect(fake.started, isEmpty);
    d.dispose();
  });

  testWidgets('← and Esc go back; the quick path is as it was', (tester) async {
    final (fake, d) = await _sidebar(tester);
    await _open(tester);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('No other sessions here'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    await _key(tester, LogicalKeyboardKey.arrowDown); // codex → ante
    // The hint follows the highlight; a click on it opens Ante's.
    expect(
      find.descendant(
        of: find.ancestor(of: find.text('Ante'), matching: find.byType(Row)),
        matching: find.text('Sessions'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Sessions'));
    await tester.pumpAndSettle();
    expect(find.text('Ante sessions'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.escape);
    expect(find.text('oh-my-pi'), findsOneWidget); // back, still open
    await _key(tester, LogicalKeyboardKey.enter);
    expect(fake.started.single.agent, 'ante');
    expect(fake.opened, isEmpty);
    d.dispose();
  });

  testWidgets('one open in a terminal asks first; a gone folder can’t open', (
    tester,
  ) async {
    final (fake, d) = await _sidebar(tester);
    fake.sessions = _found;
    await _open(tester); // no folder: every folder's
    await _key(tester, LogicalKeyboardKey.arrowUp); // codex → claude
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('Claude sessions'), findsOneWidget);
    expect(
      find.textContaining('both will write'),
      findsNothing,
    ); // Claude tells
    expect(find.textContaining('open in a terminal'), findsOneWidget);
    // Each one's folder, after its time.
    expect(find.textContaining(', nushi', findRichText: true), findsWidgets);
    expect(find.textContaining(', relay', findRichText: true), findsOneWidget);
    await tester.tap(find.textContaining('folder gone'));
    await tester.pumpAndSettle();
    expect(find.text('Claude sessions'), findsOneWidget); // nothing happened
    await tester.tap(find.text('More'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(fake.listed.last.cursor, 'p2');
    expect(find.text('Older one'), findsOneWidget);
    await tester.tap(find.text('Fix the flaky test'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        "It's open in a terminal. Both will write to its history, and "
        "neither sees the other's turns.",
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(fake.opened.single.sessionId, 's1');
    expect(fake.opened.single.folder, '/Users/me/nushi'); // its own
    d.dispose();
  });

  testWidgets('one open elsewhere, for an agent with one writer, can’t open', (
    tester,
  ) async {
    final (fake, d) = await _sidebar(tester);
    fake.sessions = (_) => ListAgentSessionsResponse(
      canList: true,
      seesOpen: true,
      oneWriter: true,
      sessions: [
        FoundSession(sessionId: 'c1', title: 'Busy', openIn: 'another app'),
        FoundSession(sessionId: 'c2', title: 'Free'),
      ],
    );
    await _open(tester);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    await tester.tap(find.text('Busy'));
    await tester.pumpAndSettle();
    await _key(tester, LogicalKeyboardKey.enter); // the first: still not
    expect(fake.opened, isEmpty);
    expect(find.text('Open it here too?'), findsNothing);
    await tester.tap(find.text('Free'));
    await tester.pumpAndSettle();
    expect(fake.opened.single.sessionId, 'c2');
    d.dispose();
    // On the Mac: as a phone (a test's platform unless it says), the
    // filter's caret has a handle under it, over the first row, which
    // took the click meant for Busy.
  }, variant: onMac);

  testWidgets('the arrows keep the selected session in view', (tester) async {
    final (fake, d) = await _sidebar(tester);
    fake.sessions = (_) => ListAgentSessionsResponse(
      canList: true,
      sessions: [
        for (var i = 0; i < 30; i++)
          FoundSession(sessionId: 's$i', title: 'Session $i', folder: '/x'),
      ],
    );
    await _open(tester);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    for (var i = 0; i < 29; i++) {
      await _key(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(find.text('Session 29').hitTestable(), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.arrowDown); // wraps to the first
    expect(find.text('Session 0').hitTestable(), findsOneWidget);
    d.dispose();
  });

  testWidgets('on a short window the arrows keep the selected agent in view', (
    tester,
  ) async {
    viewport(tester, const Size(700, 280));
    final (fake, d) = await _sidebar(tester);
    await _open(tester);
    expect(find.text('Freehand').hitTestable(), findsNothing); // cut off
    // Down from Codex past the window's foot, row by row.
    for (final title in ['Ante', 'oh-my-pi', 'OpenCode', 'Pi', 'PiG']) {
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(find.text(title).hitTestable(), findsOneWidget, reason: title);
    }
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(find.text('Freehand').hitTestable(), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.arrowDown); // wraps to the first
    expect(find.text('Claude').hitTestable(), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.arrowUp); // wraps to the last
    expect(find.text('Freehand').hitTestable(), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(fake.started.last.agent, 'freehand');
    d.dispose();
  });

  testWidgets('an agent that can’t list says so', (tester) async {
    final (fake, d) = await _sidebar(tester);
    fake.sessions = (_) => ListAgentSessionsResponse();
    await _open(tester);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text("Codex can't list its sessions."), findsOneWidget);
    // Back, Codex offers no Sessions any more while the app runs.
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('Codex'), findsOneWidget);
    expect(find.text('Sessions'), findsNothing);
    d.dispose();
  });

  for (final (name, tokens) in [
    ('dark', Tokens.dark),
    ('light', Tokens.light),
  ]) {
    testWidgets('the dialog ($name)', (tester) async {
      viewport(tester, const Size(700, 400));
      final (fake, d) = await _sidebar(tester, tokens: tokens);
      fake.agents = _notAllReady();
      d.cantStart['ante'] =
          "Ante isn't installed: there's no ante on PATH or in ~/.ante/bin";
      await tester.tap(find.byTooltip('New chat here'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Dialog),
        matchesGoldenFile('goldens/new_chat_$name.png'),
      );
      d.dispose();
    });
    testWidgets('the sessions ($name)', (tester) async {
      viewport(tester, const Size(700, 400));
      final (fake, d) = await _sidebar(tester, tokens: tokens);
      fake.sessions = _found;
      await _open(tester);
      await _key(tester, LogicalKeyboardKey.arrowUp); // Claude
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await expectLater(
        find.byType(Dialog),
        matchesGoldenFile('goldens/sessions_$name.png'),
      );
      d.dispose();
    });
  }
}
