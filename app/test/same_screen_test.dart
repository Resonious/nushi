import 'dart:async';
import 'dart:convert';

import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/agents/mcp/mcp.dart';
import 'package:nushi/changes/diff_box.dart';
import 'package:nushi/changes/diff_places.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/kept_scrolls.dart' show KeptScroll, scrollsMost;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/github_files.dart';
import 'package:nushi/github/github_view.dart' show forgetGitHubView, showItem;
import 'package:nushi/github/pulls/github_pull.dart';
import 'package:nushi/github/pulls/pull_lights.dart' show PullSection;
import 'package:nushi/github/pulls/pull_viewed.dart' show FileHead, FoldedDiff;
import 'package:nushi/jira/jira_issue.dart';
import 'package:nushi/jira/jira_view.dart' show forgetJiraView, showIssue;
import 'package:nushi/main.dart';
import 'package:nushi/run_state.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/tasks/workflow_pane.dart';
import 'package:sumi/sumi.dart';

import 'fake_daemon.dart';
import 'github_fixture.dart' show item, pull, pullCommits, ref;
import 'harness.dart';
import 'jira_fixture.dart' show issue, testSite;
import 'shown_source.dart';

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

/// Chat c's related worktrees, none but in their tests.
List<RelatedWorktree> _related = const [];

/// The files of pull request 1 GitHub says are viewed, none but in their
/// test.
List<String> _viewed = const [];

/// How many rows GitHub's inbox and Jira's list have past their own: a
/// long list, in the tests of where they were scrolled.
int _more = 0;

/// A related worktree of chat c's, [name] its branch.
RelatedWorktree _worktree(String name) => RelatedWorktree(
  path: '/Users/me/nushi/.claude/worktrees/$name',
  branch: name,
  baseCommit: 'b' * 40,
  lastHead: 'c' * 40,
  state: 'present',
);

/// Chat c's files the Files pane can open, by path in its folder; none
/// but in their tests.
Map<String, String> _files = const {};

/// The fake the app last launched on.
late FakeDaemon _faked;

/// The daemon: chat c in a git folder with two commits, GitHub's pull
/// request 1 (the chat's too) and issue 2, Jira's issues, and
/// [_related].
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
      ..streams = _watchFiles
      ..answer = (input) => switch (input) {
        GetRelatedWorktreesRequest() => GetRelatedWorktreesResponse(
          worktrees: _related,
        ),
        GetRelatedWorktreeStatsRequest(:final paths) =>
          GetRelatedWorktreeStatsResponse(
            stats: [
              for (final p in paths)
                RelatedWorktreeStats(path: p, files: 1, added: 1, removed: 1),
            ],
          ),
        GetDiffRequest(:final folder) when folder.contains('/worktrees/') =>
          GetDiffResponse(
            files: [
              FileChange(
                path: 'hedge.txt',
                oldText: _long.replaceAll('0', 'o'),
                newText: _long,
                added: 1,
                removed: 1,
              ),
            ],
          ),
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
        ListGitHubInboxRequest() => ListGitHubInboxResponse(
          mine: [for (var n = 1; n <= _more; n++) item(100 + n, 'Bed $n')],
          mineTotal: _more,
        ),
        GetGitHubPullRequest() => GetGitHubPullResponse(pull: pull()),
        GetGitHubCommitsRequest() => pullCommits(),
        GetGitHubViewedRequest() => GetGitHubViewedResponse(viewed: _viewed),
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
            for (var n = 1; n <= _more; n++)
              issue('ACME-${100 + n}', 'Weed bed $n', 'To Do', 'new'),
          ],
        ),
        GetJiraIssueRequest(:final key) => GetJiraIssueResponse(
          issue: issue(key, 'The sidebar flickers', 'To Do', 'new'),
        ),
        FindChatFilesRequest(:final paths) when _files.isNotEmpty =>
          FindChatFilesResponse(found: paths),
        _ => null,
      };

/// Chat c's file of [_files] a Files pane tab watches; closed after the
/// test.
Stream<Object>? _watchFiles(Object input) {
  if (input is! WatchChatFileRequest) return null;
  final text = _files[input.path];
  if (text == null) return null;
  final s = StreamController<WatchChatFileResponse>()
    ..add(
      WatchChatFileResponse(
        path: '/Users/me/nushi/${input.path}',
        data: utf8.encode(text),
        size: Int64(text.length),
      ),
    );
  addTearDown(s.close);
  return s.stream;
}

/// The app on a new [_fake], nothing picked by the test.
Future<Daemon> _launch(WidgetTester tester) async {
  viewport(tester, const Size(1700, 900));
  _faked = _fake();
  final d = await _faked.connect(tester);
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return d;
}

/// Quits [d] as an update does (the app goes to the back, then away) and
/// launches again: nothing in memory, the prefs read from `app.json` as a
/// new launch reads them ([edit] changes it first), a new daemon.
Future<Daemon> _relaunch(
  WidgetTester tester,
  Daemon d, {
  void Function(Map<String, Object?> saved)? edit,
}) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  await tester.pump();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
  await closeView(tester, d);
  final saved = {...readSaved()};
  edit?.call(saved);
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

/// The diffs the last launch read in the related worktree [name].
int _readsOf(String name) => _faked.calls
    .whereType<GetDiffRequest>()
    .where((r) => r.folder == _worktree(name).path)
    .length;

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

  // A related worktree's diff a click read comes back read, the same call
  // a click makes, once; one never read stays unread (ADR 0081's
  // amendment of 2026-12-02).
  group('a related worktree', () {
    setUp(() {
      _related = [_worktree('hedge'), _worktree('lawn')];
      addTearDown(() => _related = const []);
    });

    testWidgets('read before comes back read, at its line', (tester) async {
      var d = await _launch(tester);
      final c = d.chats['c']!;
      d.select('c');
      c.tab.value = ChatTab.changes;
      await tester.pumpAndSettle();
      c.related.pick(_worktree('hedge').path); // as its row's click does
      await tester.pumpAndSettle();
      expect(_readsOf('hedge'), 1);
      expect(_diffOf(tester), 'hedge.txt');
      final at = await _scrollDiff(tester, 900);
      d = await _relaunch(tester, d);
      expect(d.chats['c']!.tab.value, ChatTab.changes);
      await _placedUnseen(tester, at);
      await tester.pumpAndSettle();
      expect(d.chats['c']!.related.shown, _worktree('hedge').path);
      expect(_diffOf(tester), 'hedge.txt');
      expect(find.text('Show its changes'), findsNothing);
      expect(_diffScroll(tester).pixels, closeTo(at, 1));
      expect(_readsOf('hedge'), 1);
      expect(_readsOf('lawn'), 0);
      // Shown again, it stays as read.
      d.chats['c']!.tab.value = ChatTab.chat;
      await tester.pumpAndSettle();
      d.chats['c']!.tab.value = ChatTab.changes;
      await tester.pumpAndSettle();
      expect(_readsOf('hedge'), 1);
      await closeView(tester, d);
    }, variant: onMac);

    testWidgets('never read stays unread', (tester) async {
      var d = await _launch(tester);
      final c = d.chats['c']!;
      d.select('c');
      await tester.pumpAndSettle();
      // Picked while Changes isn't shown: its read waits for the tab.
      c.related.pick(_worktree('hedge').path);
      await tester.pumpAndSettle();
      expect(_readsOf('hedge'), 0);
      d = await _relaunch(tester, d);
      d.chats['c']!.tab.value = ChatTab.changes;
      await tester.pumpAndSettle();
      expect(d.chats['c']!.related.shown, isNull);
      expect(_readsOf('hedge'), 0);
      expect(_readsOf('lawn'), 0);
      await closeView(tester, d);
    }, variant: onMac);

    testWidgets('removed since comes back as the chat’s folder', (
      tester,
    ) async {
      var d = await _launch(tester);
      final c = d.chats['c']!;
      d.select('c');
      c.tab.value = ChatTab.changes;
      await tester.pumpAndSettle();
      c.related.pick(_worktree('hedge').path);
      await tester.pumpAndSettle();
      expect(_readsOf('hedge'), 1);
      _related = [_worktree('hedge')..state = 'removed', _worktree('lawn')];
      d = await _relaunch(tester, d);
      await tester.pumpAndSettle();
      expect(d.chats['c']!.related.shown, isNull);
      expect(_readsOf('hedge'), 0);
      await closeView(tester, d);
    }, variant: onMac);
  });

  // A viewed file opened again by hand stays open, and another folded by
  // hand stays folded: someone mid-review comes back to the same files.
  testWidgets('the same files folded in a pull request’s Files changed', (
    tester,
  ) async {
    _viewed = ['FAIL'];
    addTearDown(() => _viewed = const []);
    Future<void> show(String path) async {
      await tester.tap(
        find
            .descendant(of: find.byType(GitHubFiles), matching: find.text(path))
            .first,
      );
      await tester.pumpAndSettle();
    }

    var d = await _launch(tester);
    openPullAt(ref(1), PullSection.files);
    showItem(d, ref(1), pull: true);
    await tester.pumpAndSettle();
    await show('FAIL');
    expect(find.byType(FoldedDiff), findsOne); // viewed: folded
    await tester.tap(find.byTooltip('Show the diff'));
    await tester.pumpAndSettle();
    expect(_diffOf(tester), 'FAIL');
    await show('sub.go');
    expect(_diffOf(tester), 'sub.go');
    await tester.tap(find.byTooltip('Fold'));
    await tester.pumpAndSettle();
    expect(find.byType(FoldedDiff), findsOne);
    d = await _relaunch(tester, d);
    expect(find.byType(GitHubFiles), findsOne);
    expect(tester.widget<FileHead>(find.byType(FileHead)).file.path, 'sub.go');
    expect(find.byType(FoldedDiff), findsOne);
    expect(_diffOf(tester), isNull);
    await show('FAIL');
    expect(tester.widget<FileHead>(find.byType(FileHead)).viewed, isTrue);
    expect(_diffOf(tester), 'FAIL');
    expect(find.byType(FoldedDiff), findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  // A file in the Files pane comes back folded as it was, at its top
  // line (B-FOLD-9, spec C.1.4): the code view's only, so nothing to check
  // under `codeTextReadOnly` false.
  group('a folded file', () {
    const path = 'src/beds.go';
    setUp(() {
      _files = {
        path: [for (var i = 0; i < 200; i++) 'func bed$i() {\n\tplant($i)\n}']
            .join('\n'),
      };
      addTearDown(() => _files = const {});
    });

    /// The code view's controller.
    CodeTextController code(WidgetTester tester) =>
        tester.widget<CodeText>(find.byType(CodeText)).controller;

    testWidgets('comes back folded at its top line', (tester) async {
      if (!codeTextReadOnly) return;
      filesChats.value = {'c'};
      var d = await _launch(tester);
      d
        ..select('c')
        ..chats['c']!.openInFiles(path);
      await tester.pumpAndSettle();
      await flushWork(tester);
      var c = code(tester)..restore(const CodePlace(topLine: 120));
      await tester.pumpAndSettle();
      expect(c.fold(123), isTrue);
      expect(c.fold(129), isTrue);
      await tester.pumpAndSettle();
      expect(c.place.topLine, 120);

      d = await _relaunch(tester, d);
      await flushWork(tester);
      c = code(tester);
      expect([for (final b in c.folds.blocks) b.header], [123, 129]);
      expect(c.place.topLine, 120);
      await closeView(tester, d);
    }, variant: macCodeViews);
  });

  // Where a plain list or page was scrolled comes back, by its pixels
  // (kept_scrolls.dart).
  group('where it was scrolled', () {
    setUp(() {
      _more = 60;
      addTearDown(() => _more = 0);
    });

    /// The page's scroll, kept across launches.
    ScrollPosition at(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.byWidgetPredicate(
            (w) => w is Scrollable && w.controller is KeptScroll,
          ),
        )
        .position;

    /// Scrolls the page [by] pixels down with the mouse's wheel; where it
    /// ended.
    Future<double> scroll(WidgetTester tester, double by) async {
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      final box = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is Scrollable && w.controller is KeptScroll,
        ),
      );
      await tester.sendEventToBinding(pointer.hover(box.center));
      await tester.sendEventToBinding(pointer.scroll(Offset(0, by)));
      await tester.pumpAndSettle();
      final pixels = at(tester).pixels;
      expect(pixels, greaterThan(0));
      return pixels;
    }

    /// Launches onto what [open] shows, scrolls it down and relaunches;
    /// checks it comes back there.
    Future<void> comesBack(
      WidgetTester tester,
      void Function(Daemon d) open,
    ) async {
      var d = await _launch(tester);
      open(d);
      await tester.pumpAndSettle();
      final was = await scroll(tester, 500);
      d = await _relaunch(tester, d);
      expect(at(tester).pixels, closeTo(was, 1));
      await closeView(tester, d);
    }

    testWidgets('a Settings page', (tester) async {
      await comesBack(
        tester,
        (d) => d.openSettings(section: SettingsSection.shortcuts),
      );
    }, variant: onMac);

    testWidgets('a pull request’s Overview', (tester) async {
      await comesBack(tester, (d) => showItem(d, ref(1), pull: true));
    }, variant: onMac);

    testWidgets('GitHub’s inbox', (tester) async {
      await comesBack(tester, (d) => d.go(const GitHubPlace()));
    }, variant: onMac);

    testWidgets('Jira’s list', (tester) async {
      await comesBack(tester, (d) => d.go(const JiraPlace()));
    }, variant: onMac);

    testWidgets('kept past its end: at its end; a wrong one: at its top', (
      tester,
    ) async {
      var d = await _launch(tester);
      d.openSettings(section: SettingsSection.shortcuts);
      await tester.pumpAndSettle();
      await scroll(tester, 500);
      const page = 'settings Keyboard shortcuts';
      d = await _relaunch(
        tester,
        d,
        edit: (saved) => saved['scrolls'] = {page: 5e5},
      );
      expect(at(tester).pixels, at(tester).maxScrollExtent);
      expect(at(tester).outOfRange, isFalse);
      for (final wrong in [-40, 'far', 2e6, null]) {
        d = await _relaunch(
          tester,
          d,
          edit: (saved) => saved['scrolls'] = {page: wrong},
        );
        expect(at(tester).pixels, 0, reason: '$wrong');
      }
      await closeView(tester, d);
    }, variant: onMac);

    test('the last 20 pages kept, each a long name at most', () {
      scrollsKept.readFrom({
        'scrolls': {
          for (var i = 0; i < 30; i++) 'page $i': 10.0,
          'x' * 2000: 10.0,
        },
      });
      expect(scrollsKept.value, hasLength(scrollsMost));
      expect(scrollsKept.value.keys.last, 'page 29');
    });
  });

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
