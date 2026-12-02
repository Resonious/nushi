import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chat.dart';
import 'package:nushi/daemon.dart';
import 'package:nushi/diff_box.dart';
import 'package:nushi/diff_places.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github_files.dart';
import 'package:nushi/github_pull.dart';
import 'package:nushi/github_view.dart' show forgetGitHubView, showItem;
import 'package:nushi/jira_issue.dart';
import 'package:nushi/jira_view.dart' show forgetJiraView, showIssue;
import 'package:nushi/main.dart';
import 'package:nushi/mcp.dart';
import 'package:nushi/pull_lights.dart' show PullSection;
import 'package:nushi/run_state.dart';
import 'package:nushi/settings.dart';
import 'package:nushi/workflow_pane.dart';

import 'fake_daemon.dart';
import 'github_fixture.dart' show pull, pullCommits, ref;
import 'harness.dart';
import 'jira_fixture.dart' show issue, testSite;

// The same screen after a relaunch (ADR 0027's amendment of 2026-12-02):
// an update quits the app and opens the new one at once, and the window
// shows what it showed: the view, what's selected in it, its panes. One
// test for each place in the chat's place and each tab of a chat, made by
// an exhaustive switch over `Place` and `ChatTab`: a new view without its
// row here doesn't compile. Settings' and a few panes' rows follow.

/// A long file, so its diff scrolls.
final String _long = [for (var i = 1; i <= 400; i++) 'bed $i'].join('\n');

/// The chat's pull request: GitHub's pull request 1.
final GitHubLink _link = GitHubLink(
  host: 'github.com',
  repo: pull().item.ref.repo,
  number: 1,
  id: 'PR_1',
  pull: true,
);

/// The daemon: chat c in a git folder with two commits, GitHub's pull
/// request 1 (the chat's too) and issue 2, Jira's issues.
FakeDaemon _fake() =>
    FakeDaemon([
        chat('c', 'claude', 'Prune the roses')
          ..pull = _link
          ..pulls.add(_link),
      ])
      ..chatItems['c'] = [
        userSays('u', 'Plan the beds'),
        Item(
          id: 'w',
          kind: ItemKind.ITEM_KIND_TOOL_CALL,
          title: 'Workflow',
          status: 'completed',
          workflow: Workflow(name: 'beds', state: 'done'),
        ),
      ]
      ..answer = (input) => switch (input) {
        GetFolderStatusRequest() => GetFolderStatusResponse(
          git: true,
          branch: 'feature',
          defaultBase: 'main',
        ),
        ListCommitsRequest() => ListCommitsResponse(
          commits: [
            for (final n in ['two', 'one'])
              Commit(hash: n, short: n, subject: 'Commit $n'),
          ],
        ),
        GetDiffRequest(:final commit) when commit == 'one' => GetDiffResponse(
          files: [
            FileChange(path: 'mulch.txt', newText: 'mulch\n', added: 1),
            FileChange(
              path: 'beds.txt',
              oldText: _long.replaceAll('0', 'o'),
              newText: _long,
              added: 1,
              removed: 1,
            ),
          ],
        ),
        GetDiffRequest(:final commit) when commit == 'two' => GetDiffResponse(
          files: [FileChange(path: 'two.txt', newText: 'two\n', added: 1)],
        ),
        GetWorkflowRequest() => GetWorkflowResponse(
          agents: [
            WorkflowAgent(id: 'w1', label: 'Weeder', state: 'done'),
            WorkflowAgent(id: 'w2', label: 'Waterer', state: 'done'),
          ],
        ),
        GetWorkflowAgentRequest() => GetWorkflowAgentResponse(),
        FindChatPullRequest() => FindChatPullResponse(
          host: 'github.com',
          repo: pull().item.ref.repo,
          branch: pull().head,
          pull: _link,
        ),
        ListGitHubHostsRequest() => ListGitHubHostsResponse(
          hosts: [
            GitHubHost(host: 'github.com', login: 'afrase', source: 'gh'),
          ],
        ),
        ListGitHubInboxRequest() => ListGitHubInboxResponse(),
        GetGitHubPullRequest() => GetGitHubPullResponse(pull: pull()),
        GetGitHubCommitsRequest() => pullCommits(),
        GetGitHubFilesRequest() => GetGitHubFilesResponse(
          files: [
            FileChange(path: 'sub.go', newText: 'package add\n', added: 1),
            FileChange(path: 'FAIL', newText: _long, added: 400),
          ],
        ),
        ListJiraSitesRequest() => ListJiraSitesResponse(sites: [testSite]),
        ListJiraIssuesRequest() => ListJiraIssuesResponse(
          issues: [
            issue('ACME-12', 'Log in with a passkey', 'In Progress', 'new'),
            issue('ACME-9', 'The sidebar flickers', 'To Do', 'new'),
          ],
        ),
        GetJiraIssueRequest(:final key) => GetJiraIssueResponse(
          issue: issue(key, 'The sidebar flickers', 'To Do', 'new'),
        ),
        _ => null,
      };

/// The app on a new [_fake], nothing picked by the test.
Future<Daemon> _launch(WidgetTester tester) async {
  viewport(tester, const Size(1700, 900));
  final d = await _fake().connect(tester);
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return d;
}

/// Quits [d] as an update does (the app goes to the back, then away) and
/// launches again: nothing in memory, the prefs read from `app.json` as a
/// new launch reads them, a new daemon.
Future<Daemon> _relaunch(WidgetTester tester, Daemon d) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  await tester.pump();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
  await closeView(tester, d);
  final saved = readSaved();
  forgetRunState();
  forgetGitHubView();
  forgetJiraView();
  for (final p in allPrefs) {
    p.readFrom(saved);
  }
  return await _launch(tester);
}

/// The diff shown, by its file.
String? _diffOf(WidgetTester tester) => switch (find.byType(DiffBox)) {
  final f when f.evaluate().isNotEmpty =>
    tester.widget<DiffBox>(f.first).change.path,
  _ => null,
};

/// The diff's scroll position (side by side: its new side's, the right).
ScrollPosition _diffScroll(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(DiffBox),
            matching: find.byType(Scrollable),
          )
          .last,
    )
    .position;

/// Scrolls the diff shown [by] pixels down with the mouse's wheel, as a
/// person does (the pane scrolled leads, the other follows); where it
/// ended.
Future<double> _scrollDiff(WidgetTester tester, double by) async {
  final pointer = TestPointer(1, PointerDeviceKind.mouse);
  // On the right pane's code, side by side.
  final box = tester.getRect(find.byType(DiffBox));
  final at = Offset(box.left + box.width * 0.8, box.center.dy);
  await tester.sendEventToBinding(pointer.hover(at));
  await tester.sendEventToBinding(pointer.scroll(Offset(0, by)));
  await tester.pumpAndSettle();
  final pixels = _diffScroll(tester).pixels;
  expect(pixels, greaterThan(0));
  return pixels;
}

/// Pumps the relaunched app frame by frame until the diff is placed,
/// checking that whenever it can be seen it is already at [at]: no frame
/// shows it elsewhere first.
Future<void> _placedUnseen(WidgetTester tester, double at) async {
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    final scope = find.byType(DiffPlaceScope);
    if (scope.evaluate().isEmpty) continue;
    final seen =
        tester
            .widget<Opacity>(
              find.descendant(of: scope, matching: find.byType(Opacity)).first,
            )
            .opacity >
        0;
    if (!seen) continue;
    expect(_diffScroll(tester).pixels, closeTo(at, 1));
    return;
  }
  fail('the diff never showed');
}

/// One row for each place in the chat's place: what to put the window on,
/// and what must show after the relaunch.
Future<void> Function(WidgetTester) _place(Place place) => switch (place) {
  ChatPlace() => (tester) async {
    var d = await _launch(tester);
    d.select('c');
    await tester.pumpAndSettle();
    d = await _relaunch(tester, d);
    expect(d.place, isA<ChatPlace>());
    expect(d.selectedId, 'c');
    await closeView(tester, d);
  },
  GitHubPlace() => (tester) async {
    var d = await _launch(tester);
    openPullAt(ref(1), PullSection.files);
    showItem(d, ref(1), pull: true);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(GitHubFiles),
        matching: find.text('FAIL'),
      ),
    );
    await tester.pumpAndSettle();
    expect(_diffOf(tester), 'FAIL');
    final at = await _scrollDiff(tester, 600);
    d = await _relaunch(tester, d);
    expect(d.place, isA<GitHubPlace>());
    expect(
      tester.widget<GitHubPullPane>(find.byType(GitHubPullPane)).ref.number,
      1,
    );
    expect(find.byType(GitHubFiles), findsOne);
    expect(_diffOf(tester), 'FAIL');
    expect(_diffScroll(tester).pixels, closeTo(at, 1));
    await closeView(tester, d);
  },
  JiraPlace() => (tester) async {
    var d = await _launch(tester);
    showIssue(d, testSite.id, 'ACME-9');
    await tester.pumpAndSettle();
    d = await _relaunch(tester, d);
    expect(d.place, isA<JiraPlace>());
    expect(
      tester.widget<JiraIssuePane>(find.byType(JiraIssuePane)).issueKey,
      'ACME-9',
    );
    await closeView(tester, d);
  },
};

/// One row for each tab of a chat.
Future<void> Function(WidgetTester) _tab(ChatTab tab) => switch (tab) {
  // The transcript's own place is transcript_anchor's tests'; here, the
  // workflow pane open on one agent's steps.
  ChatTab.chat => (tester) async {
    var d = await _launch(tester);
    d
      ..select('c')
      ..chats['c']!.pane.value = 'w';
    await tester.pumpAndSettle();
    await tester.tap(find.text('Waterer'));
    await tester.pumpAndSettle();
    d = await _relaunch(tester, d);
    expect(d.chats['c']!.tab.value, ChatTab.chat);
    expect(d.chats['c']!.pane.value, 'w');
    expect(find.byType(WorkflowPane), findsOne);
    expect(find.text('Weeder'), findsNothing); // the agents' list
    await closeView(tester, d);
  },
  // Commits, the older commit picked, a file of it, its diff scrolled.
  ChatTab.changes => (tester) async {
    var d = await _launch(tester);
    final c = d.chats['c']!..scope = 'commits';
    d.select('c');
    c.tab.value = ChatTab.changes;
    await tester.pumpAndSettle();
    await tester.tap(find.text('Commit one'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('beds.txt', findRichText: true).first);
    await tester.pumpAndSettle();
    expect(_diffOf(tester), 'beds.txt');
    final at = await _scrollDiff(tester, 900);
    d = await _relaunch(tester, d);
    expect(d.chats['c']!.tab.value, ChatTab.changes);
    await _placedUnseen(tester, at);
    await tester.pumpAndSettle();
    expect(_diffOf(tester), 'beds.txt');
    expect(find.text('mulch.txt  +1', findRichText: true), findsOne);
    expect(_diffScroll(tester).pixels, closeTo(at, 1));
    await closeView(tester, d);
  },
  // Files changed, the second file shown.
  ChatTab.pull => (tester) async {
    var d = await _launch(tester);
    d.select('c');
    d.chats['c']!.tab.value = ChatTab.pull;
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Files changed').first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(GitHubFiles),
        matching: find.text('FAIL'),
      ),
    );
    await tester.pumpAndSettle();
    d = await _relaunch(tester, d);
    expect(d.chats['c']!.tab.value, ChatTab.pull);
    expect(find.byType(GitHubFiles), findsOne);
    expect(_diffOf(tester), 'FAIL');
    await closeView(tester, d);
  },
};

void main() {
  setUpAll(loadFonts);

  for (final place in const <Place>[ChatPlace(), GitHubPlace(), JiraPlace()]) {
    testWidgets('the same screen in ${place.runtimeType}', (tester) async {
      await _place(place)(tester);
    }, variant: onMac);
  }

  for (final tab in ChatTab.values) {
    testWidgets('the same screen on a chat’s ${tab.name} tab', (tester) async {
      await _tab(tab)(tester);
    }, variant: onMac);
  }

  testWidgets('the same screen in Settings › MCP servers, on its folder', (
    tester,
  ) async {
    var d = await _launch(tester);
    d.showMcp('/Users/me/herbs');
    await tester.pumpAndSettle();
    d = await _relaunch(tester, d);
    expect(d.settingsOpen?.section, SettingsSection.mcp);
    expect(
      tester.widget<McpView>(find.byType(McpView)).folder,
      '/Users/me/herbs',
    );
    await closeView(tester, d);
  }, variant: onMac);
}
