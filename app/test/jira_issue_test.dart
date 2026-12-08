import 'dart:async';
import 'dart:convert';

import 'package:fixnum/fixnum.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/controls/toast.dart' show ToastLine;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/jira/jira_issue.dart';
import 'package:nushi/jira/jira_issue_parts.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/motion/spinner.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// A red 8×8 PNG.
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAEUlEQVR42mO4o6aGFTEMLQkA'
  'F/tKAVIwUJgAAAAASUVORK5CYII=',
);

JiraIssue _issue() => JiraIssue(
  key: 'ACME-12',
  summary: 'Log in with a passkey',
  type: 'Story',
  status: 'In Progress',
  statusCategory: 'indeterminate',
  priority: 'High',
  assignee: 'Test User',
  reporter: 'Ann Lee',
  created: msAgo(const Duration(days: 3)),
  updated: msAgo(const Duration(hours: 2)),
  labels: ['auth'],
  url: 'https://acme.atlassian.net/browse/ACME-12',
  description:
      '## What\n\nLet people sign in with a **passkey**.\n\n'
      '![screen.png](jira-attachment:10000)\n\n'
      '![beacon](https://tracker.example/p.png)',
  acceptanceCriteria: '- A passkey signs in\n- Passwords still work',
  parent: JiraIssueRef(key: 'ACME-1', summary: 'Accounts', status: 'To Do'),
  subtasks: [JiraIssueRef(key: 'ACME-13', summary: 'The API', status: 'Done')],
  links: [
    JiraLink(
      relation: 'is blocked by',
      issue: JiraIssueRef(key: 'ACME-9', summary: 'Sessions', status: 'To Do'),
    ),
  ],
  attachments: [
    JiraAttachment(id: '10000', name: 'screen.png', mimeType: 'image/png'),
    JiraAttachment(
      id: '10001',
      name: 'notes.pdf',
      mimeType: 'application/pdf',
      size: Int64(20480),
    ),
  ],
  remoteLinks: [
    JiraRemoteLink(title: 'PR #31', url: 'https://github.com/acme/app/pull/31'),
  ],
  comments: [
    JiraComment(
      author: 'Ann Lee',
      body: 'Can we do **Safari** first?',
      created: msAgo(const Duration(hours: 5)),
    ),
    JiraComment(
      id: 'k1',
      author: 'Test User',
      body: 'Safari works; Chrome next.',
      created: msAgo(const Duration(minutes: 30)),
    ),
  ],
);

Future<(FakeDaemon, Daemon, List<String>)> _open(
  WidgetTester tester, {
  Tokens tokens = Tokens.dark,
  Object? Function(Object input)? more,
}) async {
  final opened = <String>[];
  final fake =
      FakeDaemon([
          chat('c1', 'claude', 'Passkeys: the API')
            ..jiraSite = 'acme.atlassian.net'
            ..jiraKey = 'ACME-12',
        ])
        ..answer = (input) =>
            more?.call(input) ??
            switch (input) {
              GetJiraIssueRequest() => GetJiraIssueResponse(
                issue: _issue(),
                agentWrites: [
                  JiraWrite(
                    kind: 'move',
                    to: 'In Progress',
                    chat: 'c1',
                    agent: 'claude',
                    at: msAgo(const Duration(hours: 1)),
                  ),
                  JiraWrite(
                    kind: 'comment',
                    comment: 'k1',
                    chat: 'c1',
                    agent: 'claude',
                  ),
                ],
              ),
              GetJiraAttachmentRequest(:final id) => GetJiraAttachmentResponse(
                data: id == '10000' ? _png : [],
                mimeType: 'image/png',
              ),
              ListJiraTransitionsRequest() => ListJiraTransitionsResponse(
                transitions: [
                  JiraTransition(
                    id: '21',
                    name: 'In Progress',
                    to: 'In Progress',
                  ),
                  JiraTransition(
                    id: '31',
                    name: 'Done',
                    to: 'Done',
                    fields: [
                      JiraField(
                        id: 'resolution',
                        name: 'Resolution',
                        type: 'resolution',
                        required: true,
                        options: [JiraOption(id: '1', name: 'Fixed')],
                      ),
                    ],
                  ),
                ],
              ),
              _ => null,
            };
  final d = await fake.connect(tester);
  viewport(tester, const Size(700, 1100), ratio: 3);
  await tester.pumpWidget(
    themed(
      JiraIssuePane(
        daemon: d,
        site: 'acme.atlassian.net',
        issueKey: 'ACME-12',
        onOpen: opened.add,
      ),
      tokens: tokens,
      banner: false,
    ),
  );
  await tester.pumpAndSettle();
  return (fake, d, opened);
}

/// A row of the open menu.
Finder menuRow(String label) => find.ancestor(
  of: find.textContaining(label, findRichText: true),
  matching: find.byType(MenuItemButton),
);

void main() {
  setUpAll(loadFonts);

  testWidgets('an attachment that failed is asked for again when shown '
      'again', (tester) async {
    var asked = 0;
    final fake = FakeDaemon([])
      ..answer = (input) => input is GetJiraAttachmentRequest
          ? ++asked == 1
                ? throw StateError('the keychain needs your OK')
                : GetJiraAttachmentResponse(mimeType: 'application/pdf')
          : null;
    final d = await fake.connect(tester);
    Widget image() =>
        themed(AttachmentImage(d.client, 'retry.example', '7', size: 100));
    await tester.pumpWidget(image());
    await tester.pump();
    expect(find.byIcon(Icons.broken_image), findsOneWidget);
    // Shown again (the issue opened again, after Allow…).
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(image());
    await tester.pump();
    expect(asked, 2);
    expect(find.text('[application/pdf]'), findsOneWidget);
    d.dispose();
  });

  testWidgets('only the last 8 attachments fetched are kept', (tester) async {
    final asked = <String>[];
    final fake = FakeDaemon([])
      ..answer = (input) {
        if (input is! GetJiraAttachmentRequest) return null;
        asked.add(input.id);
        return GetJiraAttachmentResponse();
      };
    final d = await fake.connect(tester);
    Future<void> show(String id) async {
      await tester.pumpWidget(
        themed(AttachmentImage(d.client, 'keep.example', id, size: 100)),
      );
      await tester.pump();
    }

    for (var i = 1; i <= 9; i++) {
      await show('$i');
    }
    await show('9'); // kept
    await show('2'); // kept, the oldest of the 8
    expect(asked, [for (var i = 1; i <= 9; i++) '$i']);
    await show('1'); // dropped when the ninth came
    expect(asked.last, '1');
    expect(asked, hasLength(10));
    d.dispose();
  });

  testWidgets('more images on screen than are kept are fetched once', (
    tester,
  ) async {
    final asked = <String>[];
    final fake = FakeDaemon([])
      ..answer = (input) {
        if (input is! GetJiraAttachmentRequest) return null;
        asked.add(input.id);
        return GetJiraAttachmentResponse();
      };
    final d = await fake.connect(tester);
    // The pane's poll and a resize rebuild every image on the page.
    for (var build = 0; build < 3; build++) {
      await tester.pumpWidget(
        themed(
          Column(
            children: [
              for (var i = 1; i <= 9; i++)
                AttachmentImage(d.client, 'many.example', '$i', size: 20),
            ],
          ),
        ),
      );
      await tester.pump();
    }
    expect(asked, [for (var i = 1; i <= 9; i++) '$i']);
    d.dispose();
  });

  testWidgets("an attachment's size in MB past a megabyte", (tester) async {
    final (_, d, _) = await _open(
      tester,
      more: (input) => input is GetJiraIssueRequest
          ? GetJiraIssueResponse(
              // No images in its text: what they fetch is kept for the
              // tests after.
              issue: JiraIssue(
                key: 'ACME-12',
                summary: 'Log in with a passkey',
                attachments: [
                  JiraAttachment(
                    id: '10002',
                    name: 'build.zip',
                    mimeType: 'application/zip',
                    size: Int64(5 << 20),
                  ),
                  JiraAttachment(
                    id: '10003',
                    name: 'notes.txt',
                    mimeType: 'text/plain',
                    size: Int64(20480),
                  ),
                ],
              ),
            )
          : null,
    );
    expect(find.text('build.zip, 5.0 MB'), findsOneWidget);
    expect(find.text('notes.txt, 20 KB'), findsOneWidget);
    d.dispose();
  });

  testWidgets('the issue whole; only its attachments load as images', (
    tester,
  ) async {
    final (fake, d, opened) = await _open(tester);
    expect(find.text('Log in with a passkey'), findsOneWidget);
    // The labels are a line of their own, so their commas never run into
    // the meta line's (issue 119).
    expect(
      find.text('Reported by Ann Lee, 3d ago, updated 2h ago'),
      findsOneWidget,
    );
    expect(find.text('Labels: auth'), findsOneWidget);
    expect(find.text('Acceptance criteria'), findsOneWidget);
    expect(find.text('[image: beacon]'), findsOneWidget);
    expect(
      fake.calls.whereType<GetJiraAttachmentRequest>().map((r) => r.id).toSet(),
      {'10000'},
    );
    expect(find.text('notes.pdf, 20 KB'), findsOneWidget);
    await tester.tap(find.text('ACME-13'));
    await tester.tap(find.text('ACME-1'));
    expect(opened, ['ACME-13', 'ACME-1']);
    await closeView(tester, d);
  });

  testWidgets('an older answer, come after a newer one, never shows', (
    tester,
  ) async {
    final hold = Completer<void>();
    var asked = 0;
    final (_, d, _) = await _open(
      tester,
      more: (input) => input is GetJiraIssueRequest && !input.cached
          ? switch (++asked) {
              // The first poll, answered after the second.
              2 => hold.future.then(
                (_) => GetJiraIssueResponse(
                  issue: _issue()..summary = 'The old summary',
                ),
              ),
              3 => GetJiraIssueResponse(
                issue: _issue()..summary = 'The new summary',
              ),
              _ => null,
            }
          : null,
    );
    await tester.pump(issuePoll);
    await tester.pump(issuePoll);
    await tester.pumpAndSettle();
    expect(find.text('The new summary'), findsOneWidget);
    hold.complete();
    await tester.pumpAndSettle();
    expect(find.text('The new summary'), findsOneWidget);
    expect(find.text('The old summary'), findsNothing);
    await closeView(tester, d);
  });

  testWidgets('a move that asks for a field', (tester) async {
    final (fake, d, _) = await _open(tester);
    await tester.tap(find.text('In Progress'));
    await tester.pumpAndSettle();
    await tester.tap(menuRow('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Resolution *'), findsOneWidget);
    await tester.tap(find.text('Pick'));
    await tester.pumpAndSettle();
    await tester.tap(menuRow('Fixed'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Done'));
    await tester.pumpAndSettle();
    final move = fake.calls.whereType<TransitionJiraIssueRequest>().single;
    expect((move.key, move.transition), ('ACME-12', '31'));
    expect(move.values, {'resolution': '1'});
    await closeView(tester, d);
  });

  testWidgets('Refresh says it works for Waits.refreshShown at least, '
      'though Jira answers at once', (tester) async {
    final (_, d, _) = await _open(tester);
    Finder spinning() => find.descendant(
      of: find.ancestor(
        of: find.byTooltip('Refresh'),
        matching: find.byType(IconTap),
      ),
      matching: find.byType(Spinner),
    );
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pump(Waits.loading);
    expect(spinning(), findsOne);
    await tester.pump(Waits.refreshShown - Waits.loading * 2);
    expect(spinning(), findsOne);
    await tester.pump(Waits.loading * 2);
    expect(spinning(), findsNothing);
    await closeView(tester, d);
  });

  testWidgets('a move picked from the status menu says it past a moment, '
      'and a second pick waits for it', (tester) async {
    final hold = Completer<TransitionJiraIssueResponse>();
    var moves = 0;
    final (_, d, _) = await _open(
      tester,
      more: (input) => input is TransitionJiraIssueRequest
          ? (++moves, hold.future).$2
          : null,
    );
    await tester.tap(find.text('In Progress'));
    await tester.pumpAndSettle();
    await tester.tap(menuRow('In Progress'));
    await tester.pump();
    await tester.pump();
    // Picked again before it's done: nothing more is sent.
    await tester.tap(find.text('In Progress').first);
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    await tester.tap(menuRow('In Progress'));
    await tester.pump();
    await tester.pump();
    expect(moves, 1);
    await tester.pump(Waits.slow);
    await tester.pump();
    expect(
      find.widgetWithText(ToastLine, 'Moving ACME-12 to In Progress…'),
      findsOne,
    );
    hold.complete(TransitionJiraIssueResponse());
    await tester.pumpAndSettle();
    expect(find.byType(ToastLine), findsNothing);
    await closeView(tester, d);
  });

  testWidgets('a comment in Markdown', (tester) async {
    final (fake, d, _) = await _open(tester);
    await tester.enterText(find.byType(TextField), 'Yes, **Safari** first.');
    await tester.pump();
    // ⌘⏎ posts it, as the button does.
    await press(tester, LogicalKeyboardKey.enter, cmd: true);
    final c = fake.calls.whereType<AddJiraCommentRequest>().single;
    expect((c.key, c.markdown), ('ACME-12', 'Yes, **Safari** first.'));
    await closeView(tester, d);
  });

  testWidgets('a comment not posted outlives the pane (a look at a chat); '
      'posted, it goes', (tester) async {
    var (fake, d, _) = await _open(tester);
    await tester.enterText(find.byType(TextField), 'Safari first?');
    await closeView(tester, d);
    (fake, d, _) = await _open(tester);
    expect(find.widgetWithText(TextField, 'Safari first?'), findsOneWidget);
    await tester.tap(find.text('Comment'));
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<AddJiraCommentRequest>(), hasLength(1));
    await closeView(tester, d);
    (fake, d, _) = await _open(tester);
    expect(find.widgetWithText(TextField, 'Safari first?'), findsNothing);
    await closeView(tester, d);
  });

  testWidgets('a chat on the issue: the dialog has it picked, a worktree on '
      'its branch; its link in the box, unsent', (tester) async {
    final (fake, d, _) = await _open(tester);
    // The chat already on it is listed, and what its agent wrote.
    expect(find.text('Passkeys: the API'), findsOneWidget);
    expect(
      find.text('Test User, 30m ago, by Claude in “Passkeys: the API”'),
      findsOneWidget,
    );
    expect(
      find.text('To In Progress, 1h ago, by Claude in “Passkeys: the API”'),
      findsOneWidget,
    );
    expect(find.text('Ann Lee, 5h ago'), findsOneWidget);
    await tester.tap(find.text('Start work'));
    await tester.pumpAndSettle();
    await tester.tap(menuRow('nushi'));
    await tester.pumpAndSettle();
    expect(find.text('Chat on ACME-12 in nushi'), findsOneWidget);
    expect(find.text('Log in with a passkey'), findsWidgets);
    expect(find.text('ACME-12-log-in-with-a-passkey'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final start = fake.started.single;
    expect(
      (
        start.folder,
        start.jiraSite,
        start.jiraKey,
        start.worktree,
        start.branch,
      ),
      (
        '/Users/me/nushi',
        'acme.atlassian.net',
        'ACME-12',
        true,
        'ACME-12-log-in-with-a-passkey',
      ),
    );
    expect(
      d.chats['c1']!.draft.text.text,
      'https://acme.atlassian.net/browse/ACME-12\n',
    );
    expect(fake.calls.whereType<SendPromptRequest>(), isEmpty);
    await closeView(tester, d);
  });

  for (final (name, tokens) in [
    ('dark', Tokens.dark),
    ('light', Tokens.light),
  ]) {
    testWidgets('golden, $name', (tester) async {
      final (_, d, _) = await _open(tester, tokens: tokens);
      // The description's image, decoded on the real clock.
      await untilReal(
        tester,
        () => tester
            .widgetList<RawImage>(find.byType(RawImage))
            .any((r) => r.image != null),
      );
      await expectLater(
        find.byType(JiraIssuePane),
        matchesGoldenFile('goldens/jira_issue_$name.png'),
      );
      await closeView(tester, d);
    });
  }
}
