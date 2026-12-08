import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/new_chat.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/sidebar/sidebar.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'jira_fixture.dart';

// A chat started on a Jira issue opens with the issue's link in its box,
// unsent: once, as it starts, and never over what's written there.

const _acme = 'acme.atlassian.net';
const _link = 'https://$_acme/browse/ACME-12';
const _folder = '/Users/me/nushi';

/// One site; ACME-12 found by its key or its link.
Object? _jira(Object input) => switch (input) {
  ListJiraSitesRequest() => ListJiraSitesResponse(
    sites: [JiraSite(id: _acme, url: 'https://$_acme')],
  ),
  FindJiraIssuesRequest() => FindJiraIssuesResponse(
    issues: [
      FoundJiraIssue(
        site: _acme,
        issue: JiraIssue(key: 'ACME-12', summary: 'Log in with a passkey'),
      ),
    ],
  ),
  _ => null,
};

/// A GitHub issue, to start work on.
final _github = GitHubItem(
  ref: GitHubRef(host: 'github.com', repo: 'acme/app', number: 31),
  title: 'Fix the login redirect',
);

/// The sidebar, Codex's chat the one there (the fake's starts give it), and
/// a button that starts work on the GitHub issue.
Future<(FakeDaemon, Daemon)> _sidebar(WidgetTester tester) async {
  final fake = FakeDaemon([chat('a', 'codex', 'Older', age: 5)])
    ..answer = _jira;
  final d = await fake.connect(tester);
  await tester.pumpWidget(
    themed(
      Row(
        children: [
          SizedBox(width: 260, child: Sidebar(daemon: d)),
          Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  startWorkOn(context, d, .github(_github), _folder),
              child: const Text('GitHub issue'),
            ),
          ),
        ],
      ),
      banner: false,
    ),
  );
  return (fake, d);
}

/// New chat for the chats' folder, then ⌘V with ACME-12's link (unless
/// not [withIssue]), then Enter: Codex's start.
Future<void> _start(WidgetTester tester, {bool withIssue = true}) async {
  await tester.tap(find.byTooltip('New chat here'));
  await tester.pumpAndSettle();
  if (withIssue) {
    await press(tester, LogicalKeyboardKey.keyV, cmd: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter); // picks it
    await tester.pumpAndSettle();
    expect(find.text('Chat on ACME-12 in nushi'), findsOneWidget);
  }
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
}

/// The clipboard holds ACME-12's link, as copied from a browser.
void _clipboard() => TestDefaultBinaryMessengerBinding
    .instance
    .defaultBinaryMessenger
    .setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': ' $_link\n'} : null,
    );

TextEditingController _box(Daemon d) => d.chats['a']!.draft.text;

void _linkIn(TextEditingController box) {
  expect(box.text, '$_link\n');
  expect(
    box.selection,
    const TextSelection.collapsed(offset: _link.length + 1),
  );
}

void main() {
  setUpAll(loadFonts);
  setUp(() {
    lastJiraSite.value = _acme;
    _clipboard();
  });

  testWidgets('Start work on a row: the link in the box, unsent, the caret '
      'after it, the box focused', (tester) async {
    final (fake, d) = await openView(
      tester,
      window: true,
      size: const Size(1700, 900),
      chats: [chat('c1', 'claude', 'Passkeys')],
    );
    await tester.tap(find.byTooltip('Start work\u2002⌘⏎'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('nushi', findRichText: true).last);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fake.started.single.jiraKey, 'ACME-9');
    final box = d.chats['c1']!.draft.text;
    expect(box.text, 'https://$_acme/browse/ACME-9\n');
    expect(box.selection.baseOffset, box.text.length);
    expect(fake.calls.whereType<SendPromptRequest>(), isEmpty);
    final focused = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<EditableText>();
    expect(focused?.controller, same(box));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('an issue picked in New chat: its link in the box, unsent', (
    tester,
  ) async {
    final (fake, d) = await _sidebar(tester);
    await _start(tester);
    expect(fake.started.single.jiraKey, 'ACME-12');
    _linkIn(_box(d));
    expect(fake.calls.whereType<SendPromptRequest>(), isEmpty);
    d.dispose();
  });

  testWidgets('picked with I and its key, the same', (tester) async {
    final (fake, d) = await _sidebar(tester);
    await tester.tap(find.byTooltip('New chat here'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ACME-12');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter); // picks it
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fake.started.single.jiraKey, 'ACME-12');
    _linkIn(_box(d));
    d.dispose();
  });

  testWidgets('no link for a chat with no issue, on a GitHub issue, or a '
      'session opened from the list', (tester) async {
    final (fake, d) = await _sidebar(tester);
    await _start(tester, withIssue: false);
    expect(fake.started, hasLength(1));
    expect(_box(d).text, isEmpty);

    await tester.tap(find.text('GitHub issue'));
    await tester.pumpAndSettle();
    expect(find.text('Chat on acme/app#31 in nushi'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fake.started.last.github.number, 31);
    expect(_box(d).text, isEmpty);

    fake.sessions = (_) => ListAgentSessionsResponse(
      canList: true,
      sessions: [FoundSession(sessionId: 's1', title: 'Earlier work')],
    );
    await tester.tap(find.byTooltip('New chat here'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fake.opened.single.sessionId, 's1');
    expect(_box(d).text, isEmpty);
    d.dispose();
  });

  testWidgets('never twice, and never over what is written', (tester) async {
    final (fake, d) = await _sidebar(tester);
    await _start(tester);
    _linkIn(_box(d));
    // The fake starts the same chat again: its box keeps the one link.
    await _start(tester);
    expect(fake.started, hasLength(2));
    _linkIn(_box(d));

    _box(d).text = 'Half a thought';
    await _start(tester);
    expect(_box(d).text, 'Half a thought');
    d.dispose();
  });

  testWidgets('a start that asks to sign in first: the link comes with the '
      'chat', (tester) async {
    final (fake, d) = await _sidebar(tester);
    final gate = fake.signInGate = Completer();
    fake
      ..startError = "couldn't start Codex: it isn't signed in."
      ..startSignIn = AgentSignIn(
        agent: 'codex',
        methods: [Option(id: 'chat-gpt', name: 'ChatGPT')],
      );
    await _start(tester);
    expect(_box(d).text, isEmpty);
    await tester.tap(find.widgetWithText(Button, 'Sign in with ChatGPT'));
    await tester.pump();
    fake.startError = null;
    gate.complete(null);
    await tester.pumpAndSettle();
    expect(fake.started, hasLength(2));
    _linkIn(_box(d));
    d.dispose();
  });
}
