import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/status.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/github_items.dart';
import 'package:nushi/github/pulls/pull_link.dart';
import 'package:nushi/github/pulls/pull_states.dart';
import 'package:nushi/main.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'github_fixture.dart' show item, pull;
import 'harness.dart';

GitHubLink _link(int n) => GitHubLink(
  host: 'github.com',
  repo: 'afrase/nushi-gh-test',
  number: n,
  id: 'PR_$n',
  pull: true,
);

/// Chats on pull requests 1 (failing), 2 (running) and 3 (passed), and
/// one without.
List<Chat> _chats() => [
  chat('a', 'claude', 'Add Sub')..pull = _link(1),
  chat('b', 'claude', 'Add Neg', age: 5)..pull = _link(2),
  chat('c', 'codex', 'Docs', age: 10)..pull = _link(3),
  chat('d', 'claude', 'No pull request', age: 15),
];

/// The chats' pull requests' rows (the chats' states).
final List<GitHubItem> _items = [
  item(1, 'Add Sub', checks: 'failure'),
  item(2, 'Add Neg', checks: 'pending', draft: true),
  item(3, 'Docs', checks: 'success', state: 'merged'),
];

Object? _states(Object input) => switch (input) {
  GetGitHubItemsRequest(:final refs) => GetGitHubItemsResponse(
    items: [
      for (final it in _items)
        if (refs.any((r) => r.number == it.ref.number)) it,
    ],
  ),
  // Whole, for a chat that's opened: its row, no thread open.
  GetGitHubPullRequest(:final ref) => GetGitHubPullResponse(
    pull: pull()
      ..item = _items.firstWhere((i) => i.ref.number == ref.number)
      ..threads.clear(),
  ),
  _ => null,
};

void main() {
  setUpAll(loadFonts);

  testWidgets("the sidebar's rows: a dot for a pull request's checks, red "
      'failing, amber running, none passed', (tester) async {
    viewport(tester, const Size(1200, 700));
    final fake = FakeDaemon(_chats())..answer = _states;
    final d = await fake.connect(tester);
    await tester.pumpWidget(NushiApp(daemon: d));
    await tester.pumpAndSettle();
    final asked = fake.calls.whereType<GetGitHubItemsRequest>();
    expect(asked, hasLength(1), reason: 'one call for every chat');
    expect(asked.single.refs.map((l) => l.number), [1, 2, 3]);
    expect(find.byTooltip('#1: checks failing'), findsOneWidget);
    expect(find.byTooltip('#2: checks running'), findsOneWidget);
    expect(find.byType(PullDot), findsNWidgets(3));
    expect(find.byTooltip('#3: checks passed'), findsNothing);
    final t = NushiTheme.of(tester.element(find.byType(PullDot).first)).t;
    Color dot(String tip) =>
        (tester
                    .widget<CustomPaint>(
                      find.descendant(
                        of: find.byTooltip(tip),
                        matching: find.byWidgetPredicate(
                          (w) => w is CustomPaint && w.painter is StatusMark,
                        ),
                      ),
                    )
                    .painter!
                as StatusMark)
            .color;
    expect(dot('#1: checks failing'), t.crashed);
    expect(dot('#2: checks running'), t.needs);
    // Each minute, quietly.
    await tester.pump(const Duration(minutes: 1));
    expect(fake.calls.whereType<GetGitHubItemsRequest>().last.quiet, isTrue);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("the chats' minute ask keeps their rows: no pull request "
      'read of its own', (tester) async {
    var state = 'open';
    final fake = FakeDaemon(_chats())
      ..answer = (input) => switch (input) {
        GetGitHubItemsRequest() => GetGitHubItemsResponse(
          items: [for (final it in _items) it.deepCopy()..state = state],
        ),
        _ => _states(input),
      };
    final d = await fake.connect(tester);
    final states = PullStates.of(d)..watch();
    await tester.pumpAndSettle();
    final link = d.chats['a']!.pull;
    expect(states.item(link)?.state, 'open');
    state = 'merged';
    await tester.pump(pullWidgetPoll);
    await tester.pumpAndSettle();
    expect(states.item(link)?.state, 'merged');
    await tester.pump(pullDonePoll);
    expect(fake.calls.whereType<GetGitHubPullRequest>(), isEmpty);
    states.unwatch();
    await closeView(tester, d);
  });

  testWidgets("a chat's linked issue rides on the chats' minute ask (its "
      "header chip's freshness), not an archived chat's", (tester) async {
    final issue = GitHubLink(
      host: 'github.com',
      repo: 'afrase/nushi-gh-test',
      number: 7,
      id: 'I_7',
    );
    final fake = FakeDaemon([
      ..._chats(),
      chat('e', 'claude', 'From an issue', age: 20)..github = issue,
      chat('f', 'claude', 'Archived', age: 25)
        ..github = (issue.deepCopy()..number = 8)
        ..archived = true,
    ])..answer = _states;
    final d = await fake.connect(tester);
    final states = PullStates.of(d);
    fake.calls.clear();
    await states.refresh();
    final asked = fake.calls.whereType<GetGitHubItemsRequest>().single;
    expect(asked.refs.map((r) => r.number), [1, 2, 3, 7]);
    d.dispose();
  });

  testWidgets("a chat's linked issue is asked for with no chat on a pull "
      'request', (tester) async {
    final issue = GitHubLink(
      host: 'github.com',
      repo: 'afrase/nushi-gh-test',
      number: 7,
      id: 'I_7',
    );
    final fake =
        FakeDaemon([
            chat('e', 'claude', 'From an issue', age: 20)..github = issue,
          ])
          ..answer = (input) => switch (input) {
            GetGitHubItemsRequest() => GetGitHubItemsResponse(
              items: [item(7, 'Crash on start', pull: false)],
            ),
            _ => null,
          };
    final d = await fake.connect(tester);
    fake.calls.clear();
    await PullStates.of(d).refresh();
    final asked = fake.calls.whereType<GetGitHubItemsRequest>().single;
    expect(asked.refs.map((r) => r.number), [7]);
    d.dispose();
  });

  testWidgets('a pull request read whole is put over its row: what only the '
      "row says stays, its checks' counts are its runs'", (tester) async {
    final fake = FakeDaemon(_chats())..answer = _states;
    final d = await fake.connect(tester);
    final items = GitHubItems.of(d);
    final states = PullStates.of(d);
    items.put(
      item(1, 'Add Sub', checks: 'pending')
        ..additions = 12
        ..mergeState = 'blocked'
        ..checkCounts = GitHubCheckCounts(running: 2),
    );
    GitHubPull whole(String checks, List<String> runs) => GitHubPull(
      item: item(1, 'Add Sub and  Mul', checks: checks, unresolved: 1),
      checks: [for (final r in runs) GitHubCheck(name: r, state: r)],
    );
    var told = 0;
    states
      ..addListener(() => told++)
      ..put(whole('pending', ['in_progress', 'queued']));
    var it = states.item(_link(1))!;
    expect(
      (it.title, it.unresolved, it.additions, it.mergeState),
      ('Add Sub and Mul', 1, 12, 'blocked'),
    );
    expect(it.checkCounts, GitHubCheckCounts(running: 2));
    // Its runs differ from the row's: the row has their counts at once,
    // by the app's one rule (checkKind).
    states.put(
      whole('failure', ['failure', 'cancelled', 'success', 'skipped']),
    );
    it = states.item(_link(1))!;
    expect((it.checks, it.additions), ('failure', 12));
    // Failed counts the cancelled too, as the daemon's rows do.
    expect(
      it.checkCounts,
      GitHubCheckCounts(failed: 2, cancelled: 1, passed: 1, skipped: 1),
    );
    expect(told, 2);
    // A change to an item no chat has tells the states' listeners nothing.
    items.put(item(9, 'Elsewhere'));
    expect(told, 2);
    d.dispose();
  });
}
