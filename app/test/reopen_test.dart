import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/chat_header.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/controls/toast.dart' show failureFor;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/items.dart';
import 'package:nushi/transcript/transcript.dart';

import 'fake_daemon.dart';
import 'harness.dart';

/// A failed reopen's notices, each with what helps.
final _notices = [
  Item(
    id: 'n1',
    kind: ItemKind.ITEM_KIND_NOTICE,
    status: 'not_ready',
    text:
        "Couldn't reopen the chat: Claude isn't installed: "
        "there's no claude on PATH",
  ),
  Item(
    id: 'n2',
    kind: ItemKind.ITEM_KIND_NOTICE,
    status: 'folder_gone',
    text: "Couldn't reopen the chat: its folder /Users/me/old-repo is gone",
  ),
  Item(
    id: 'n3',
    kind: ItemKind.ITEM_KIND_NOTICE,
    status: 'reopen_failed',
    text: "Couldn't reopen the chat: no such session",
  ),
];

ChatState _chat({bool failed = true}) => ChatState('c', '/Users/me/repo')
  ..agent = 'claude'
  ..title = 'Fix the login redirect'
  ..reopenFailed = failed
  ..asleep = !failed;

/// The calls asking to reopen a chat, by chat id.
List<String> _reopens(FakeDaemon fake) => [
  for (final c in fake.calls)
    if (c is ReopenChatRequest) c.chatId,
];

Future<Daemon> _show(
  WidgetTester tester,
  FakeDaemon fake,
  Widget Function(Daemon) child, {
  Tokens tokens = Tokens.dark,
}) async {
  final d = await fake.connect(tester);
  await tester.pumpWidget(themed(child(d), tokens: tokens, banner: false));
  await tester.pumpAndSettle();
  return d;
}

void main() {
  setUpAll(loadFonts);

  for (final (name, tokens) in [
    ('dark', Tokens.dark),
    ('light', Tokens.light),
  ]) {
    testWidgets('the header says it couldn’t start, not asleep; each '
        'notice has what helps ($name)', (tester) async {
      viewport(tester, const Size(760, 300));
      final failed = _chat();
      final d = await _show(
        tester,
        FakeDaemon([]),
        (d) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final chat in [failed, _chat(failed: false)])
              ChatHeader(
                chat,
                d,
                tab: ChatTab.chat,
                onTab: (_) {},
                panel: false,
                onPanel: () {},
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                spacing: 12,
                children: [
                  for (final n in _notices)
                    ItemView(n, failed, d, live: false, still: true),
                ],
              ),
            ),
          ],
        ),
        tokens: tokens,
      );
      expect(find.text("Couldn't start"), findsOneWidget);
      expect(find.text('Asleep'), findsOneWidget);
      for (final label in ['Agents…', 'Move…', 'Try again']) {
        expect(find.text(label), findsOneWidget);
      }
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/reopen_$name.png'),
      );
      d.dispose();
    });
  }

  testWidgets('Try again asks the daemon to reopen the chat', (tester) async {
    final fake = FakeDaemon([]);
    final chat = _chat();
    final d = await _show(
      tester,
      fake,
      (d) => ItemView(_notices[2], chat, d, live: false, still: true),
    );
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(_reopens(fake), ['c']);
    d.dispose();
  });

  testWidgets('a Try again the daemon refuses says why (ADR 0153)', (
    tester,
  ) async {
    final fake = FakeDaemon([])
      ..answer = (input) => input is ReopenChatRequest
          ? throw ConnectException(Code.unavailable, 'the agent is updating')
          : null;
    final chat = _chat();
    final d = await _show(
      tester,
      fake,
      (d) => ItemView(_notices[2], chat, d, live: false, still: true),
    );
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump(Motion.enter);
    expect(find.textContaining('the agent is updating'), findsOne);
    await tester.pump(failureFor);
    d.dispose();
  });

  testWidgets('Agents… opens Settings › Agents on the chat’s agent', (
    tester,
  ) async {
    viewport(tester, const Size(900, 700));
    final fake = FakeDaemon([]);
    final chat = _chat();
    final d = await _show(
      tester,
      fake,
      (d) => ItemView(_notices[0], chat, d, live: false, still: true),
    );
    await tester.tap(find.text('Agents…'));
    await tester.pumpAndSettle();
    expect(
      d.settingsOpen,
      const SettingsAt(SettingsSection.agents, agent: 'claude'),
    );
    d.dispose();
  });

  testWidgets('a chat picked, or the app coming to the front, asks to '
      'reopen it; an agent ready again reopens it if shown', (tester) async {
    final fake =
        FakeDaemon([
            chat(
              'c',
              'claude',
              'Shown',
              status: ChatStatus(reopenFailed: true),
            ),
            chat(
              'h',
              'claude',
              'Hidden',
              status: ChatStatus(reopenFailed: true),
            ),
          ])
          ..answer = (input) => input is GetChatRequest
              ? GetChatResponse(status: ChatStatus(reopenFailed: true))
              : null;
    final d = await fake.connect(tester);
    await tester.pumpWidget(NushiApp(daemon: d));
    await tester.pumpAndSettle();
    d.select('c');
    await tester.pumpAndSettle();
    expect(_reopens(fake), ['c']);

    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(_reopens(fake), ['c', 'c']);

    // The agent was set up: both chats may try again; only the shown one
    // asks now.
    var seq = 0;
    for (final id in ['h', 'c']) {
      fake.emit(
        EventsResponse(
          chatId: id,
          seq: Int64(++seq),
          status: ChatStatus(asleep: true),
        ),
      );
    }
    await tester.pumpAndSettle();
    expect(_reopens(fake), ['c', 'c', 'c']);
    // A reopen starting isn't an agent becoming ready.
    fake
      ..emit(
        EventsResponse(
          chatId: 'c',
          seq: Int64(++seq),
          status: ChatStatus(reopenFailed: true),
        ),
      )
      ..emit(
        EventsResponse(
          chatId: 'c',
          seq: Int64(++seq),
          status: ChatStatus(busy: true),
        ),
      );
    await tester.pump(); // the busy status, then the reopen it asks for
    await tester.pump();
    expect(_reopens(fake), ['c', 'c', 'c']);
    d.dispose();
  }, variant: onMac);

  // A chat kept though its agent deleted its session (its worktree has
  // work): quiet, not an error; Delete… instead of Try again.
  final gone = Item(
    id: 'g',
    kind: ItemKind.ITEM_KIND_NOTICE,
    status: 'session_gone',
    text:
        'Claude no longer has this session (Claude Code deletes sessions '
        'after 30 days by default). The chat stays because its worktree '
        '/Users/me/repo/.worktrees/quiet-yak has uncommitted changes: '
        'Delete… removes it and asks what to do with that.',
  );
  for (final (name, tokens) in [
    ('dark', Tokens.dark),
    ('light', Tokens.light),
  ]) {
    testWidgets('a chat whose session is gone says so quietly ($name)', (
      tester,
    ) async {
      viewport(tester, const Size(760, 200));
      final chat = _chat()..sessionGone = true;
      final d = await _show(
        tester,
        FakeDaemon([]),
        (d) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChatHeader(
              chat,
              d,
              tab: ChatTab.chat,
              onTab: (_) {},
              panel: false,
              onPanel: () {},
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: ItemView(gone, chat, d, live: false, still: true),
            ),
          ],
        ),
        tokens: tokens,
      );
      expect(find.text('Expired'), findsOneWidget);
      expect(find.text("Couldn't start"), findsNothing);
      expect(find.text('Try again'), findsNothing);
      // Delete… is in the composer's place (history_test.dart).
      expect(find.text('Delete…'), findsNothing);
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/reopen_gone_$name.png'),
      );
      d.dispose();
    });
  }

  testWidgets("a failed reopen's notice above a later line follows the "
      "chat's busy: Try again is off while a reopen runs, on after", (
    tester,
  ) async {
    final chat = _chat()
      ..load(
        GetChatResponse(
          items: [
            _notices[2],
            Item(
              id: 'b',
              kind: ItemKind.ITEM_KIND_NOTICE,
              status: 'branch_switched',
              text: 'Switched to branch main',
            ),
          ],
          seq: Int64(1),
        ),
      );
    final d = await _show(
      tester,
      FakeDaemon([]),
      (d) => ListenableBuilder(
        listenable: chat,
        builder: (context, _) =>
            Transcript(chat: chat, daemon: d, onReply: null),
      ),
    );
    VoidCallback? tryAgain() => tester
        .widget<Button>(
          find.ancestor(
            of: find.text('Try again'),
            matching: find.byType(Button),
          ),
        )
        .onPressed;
    expect(tryAgain(), isNotNull);
    for (final busy in [true, false]) {
      chat
        ..busy = busy
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(tryAgain() == null, busy);
    }
    await closeView(tester, d);
  });
}
