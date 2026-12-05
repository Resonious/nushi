import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/pulls/chat_pull.dart';
import 'package:nushi/github/pulls/pull_cache.dart';
import 'package:nushi/github/pulls/pull_link.dart';
import 'package:nushi/github/pulls/pull_skeleton.dart';
import 'package:nushi/text/clock.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'pull_fixture.dart';

final _ref = GitHubRef(host: 'github.com', repo: fixtureRepo, number: 537);

const _title = "Export sighting dates in every site's own time zone";

/// Keeps the fixture's pull request as read [ago] before the fixture's
/// now, as an earlier open would have.
void _kept(Duration ago, {GitHubPull? pull}) {
  clock = () => fixtureNow.subtract(ago);
  keepPull(_ref, pull ?? fixturePull());
  clock = () => fixtureNow;
}

void main() {
  setUpAll(loadFonts);

  testWidgets('a first open: the skeleton until GitHub answers', (
    tester,
  ) async {
    final answer = Completer<GetGitHubPullResponse>();
    final (d, _) = await openPullTab(
      tester,
      fixturePull(),
      more: (input) => input is GetGitHubPullRequest ? answer.future : null,
    );
    expect(find.byType(PullSkeleton), findsOneWidget);
    expect(find.text(_title), findsNothing);
    answer.complete(GetGitHubPullResponse(pull: fixturePull()));
    await tester.pumpAndSettle();
    expect(find.byType(PullSkeleton), findsNothing);
    expect(find.text(_title), findsOneWidget); // the head's
    expect(find.text('Updated just now'), findsOneWidget);
    d.dispose();
  }, variant: onMac);

  testWidgets('an open of a pull request read before: it shows at once, '
      '"Updated 2m ago, refreshing", then what GitHub says', (tester) async {
    _kept(const Duration(minutes: 2));
    final answer = Completer<GetGitHubPullResponse>();
    final (d, _) = await openPullTab(
      tester,
      fixturePull(),
      more: (input) => input is GetGitHubPullRequest ? answer.future : null,
    );
    expect(find.byType(PullSkeleton), findsNothing);
    expect(find.text(_title), findsOneWidget); // the head's
    expect(find.text('Merging is blocked'), findsOneWidget);
    expect(find.text('Updated 2m ago, refreshing'), findsOneWidget);
    answer.complete(
      GetGitHubPullResponse(pull: fixturePull()..item.title = 'Renamed'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Renamed'), findsOneWidget);
    expect(find.text('Updated just now'), findsOneWidget);
    // And it's what shows next time.
    expect(cachedPull(_ref)!.$2.item.title, 'Renamed');
    d.dispose();
  }, variant: onMac);

  testWidgets('after a restart (nothing in memory) it comes from the data '
      "folder; a failed ask keeps it and says it couldn't refresh, and when "
      "it's from", (tester) async {
    _kept(const Duration(minutes: 5));
    forgetPulls(disk: false);
    final (d, _) = await openPullTab(
      tester,
      fixturePull(),
      more: (input) => input is GetGitHubPullRequest
          ? Future<GetGitHubPullResponse>.error(StateError('offline'))
          : null,
    );
    expect(find.text(_title), findsOneWidget); // the head's
    expect(find.text("Couldn't refresh, as of 5m ago"), findsOneWidget);
    d.dispose();
  }, variant: onMac);

  testWidgets("the PR widget's pull request is the one kept until asked", (
    tester,
  ) async {
    _kept(const Duration(minutes: 2));
    final (d, _) = await openPullTab(
      tester,
      fixturePull(),
      open: false,
      more: (input) => input is GetGitHubPullRequest
          ? Completer<GetGitHubPullResponse>().future
          : null,
    );
    final cp = ChatPull.of(d, d.chats['c']!);
    expect(cp.pull?.item.title, _title);
    expect(cp.keptAt, fixtureNow.subtract(const Duration(minutes: 2)));
    d.dispose();
  }, variant: onMac);

  testWidgets('whole() never hands out the kept copy as current: a first '
      'ask that failed leaves it, and the next one asks GitHub', (
    tester,
  ) async {
    _kept(const Duration(minutes: 5)); // open, then
    var offline = true;
    final (d, _) = await openPullTab(
      tester,
      fixturePull(),
      more: (input) => input is GetGitHubPullRequest
          ? offline
                ? Future<GetGitHubPullResponse>.error(StateError('offline'))
                : GetGitHubPullResponse(
                    pull: fixturePull()..item.state = 'merged',
                  )
          : null,
    );
    final cp = ChatPull.of(d, d.chats['c']!);
    expect(cp.keptAt, isNotNull); // the tab's ask failed: the copy stays
    offline = false;
    final got = await cp.whole(
      tester.element(find.text(_title).first),
      cp.current!,
    );
    expect(got?.item.state, 'merged');
    d.dispose();
  }, variant: onMac);

  test('kept files: one per pull request, private, the 50 newest', () {
    // Each read a minute after the one before: which are the newest is
    // the files' times, and the same time for all would leave it to the
    // folder's order.
    for (var n = 1; n <= 52; n++) {
      clock = () => fixtureNow.add(Duration(minutes: n));
      keepPull(
        GitHubRef(host: 'github.com', repo: fixtureRepo, number: n),
        fixturePull(),
      );
    }
    forgetPulls(disk: false);
    expect(
      cachedPull(GitHubRef(host: 'github.com', repo: fixtureRepo, number: 52)),
      isNotNull,
    );
    final dir = Directory('$dataDir/pulls');
    final files = dir.listSync().whereType<File>().toList();
    expect(files.map((f) => f.uri.pathSegments.last).toSet(), {
      for (var n = 3; n <= 52; n++) 'github.com_octo_tally_$n.pb',
    });
    int mode(String path) => FileStat.statSync(path).mode & 0x1ff;
    expect(mode(dir.path), 0x1c0);
    expect(mode(files.first.path), 0x180);
  });
}
