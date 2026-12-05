import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';

import 'fake_daemon.dart';

// FakeDaemon fails as the daemon does, so a test of the app can tell what
// a reconnect or a dropped daemon changes.
void main() {
  testWidgets('each events subscription is its own, with its request', (
    tester,
  ) async {
    final fake = FakeDaemon([chat('a', 'claude', 'Fix the login')]);
    final d = await fake.connect(tester);
    expect(fake.subscriptions, hasLength(1));
    expect(fake.subscriptions.single.request.imageRefs, isTrue);

    d.relink(); // the app lets it go; the next ping subscribes again
    await tester.pump();
    expect(fake.subscriptions.single.live, isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(fake.subscriptions, hasLength(2));
    expect(fake.subscriptions.last.live, isTrue);
    d.dispose(); // its ping timer ends with the test
  });

  test('an event with nobody subscribed fails the test that sends it', () {
    final fake = FakeDaemon([]);
    expect(() => fake.emit(EventsResponse(chatId: 'a')), throwsStateError);
  });

  testWidgets('a daemon gone drops the subscription; back, the app '
      'subscribes again', (tester) async {
    final fake = FakeDaemon([chat('a', 'claude', 'Fix the login')]);
    final d = await fake.connect(tester);
    fake.down = true;
    await tester.pump();
    expect(fake.subscriptions.single.live, isFalse);
    expect(() => fake.emit(EventsResponse(chatId: 'a')), throwsStateError);
    await tester.pump(const Duration(seconds: 2));
    expect(d.connected, isFalse);
    expect(fake.subscriptions, hasLength(1)); // none while it's gone

    fake.down = false;
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(fake.subscriptions, hasLength(2));
    expect(fake.subscriptions.last.live, isTrue);
    expect(d.chats.keys, ['a']); // listed again
    d.dispose(); // its ping timer ends with the test
  });

  testWidgets('a daemon gone ends every stream it serves, not just events', (
    tester,
  ) async {
    final fake = FakeDaemon([chat('a', 'claude', 'Fix the login')])
      ..files['README.md'] = [104, 105];
    final hooked = StreamController<Object>();
    addTearDown(hooked.close);
    fake.streams = (r) => r is WatchServerLogRequest ? hooked.stream : null;
    final d = await fake.connect(tester);
    final ends = <String, Object?>{};
    void watch(String name, Stream<Object> s) => s.listen(
      (_) {},
      onError: (Object e) => ends[name] = e,
      onDone: () => ends.putIfAbsent(name, () => 'done'),
    );
    watch(
      'folder',
      d.client.watchChatFolder(
        WatchChatFolderRequest(chatId: 'a', path: '/Users/me/nushi'),
      ),
    );
    watch(
      'file',
      d.client.watchChatFile(
        WatchChatFileRequest(chatId: 'a', path: 'README.md'),
      ),
    );
    watch(
      'hooked',
      d.client.watchServerLog(WatchServerLogRequest(chatId: 'a')),
    );
    await tester.pump();
    expect(ends, isEmpty);

    fake.down = true;
    await tester.pump();
    expect(ends.keys, unorderedEquals(['folder', 'file', 'hooked']));
    for (final e in ends.values) {
      expect(
        e,
        isA<ConnectException>().having((e) => e.code, 'code', Code.unavailable),
      );
    }
    fake.putFile('README.md', [104]); // a watch the daemon dropped is gone
    await tester.pump();
    fake.down = false;
    await tester.pump(const Duration(seconds: 2));
    d.dispose(); // its ping timer ends with the test
  });

  testWidgets('GetChat answers a chat it has, with its status and the last '
      'seq sent; any other is NotFound', (tester) async {
    final fake = FakeDaemon([
      chat('a', 'claude', 'Fix the login', status: ChatStatus(asleep: true)),
    ]);
    final d = await fake.connect(tester);
    var got = await d.client.getChat(GetChatRequest(chatId: 'a'));
    expect((got.chat.id, got.status.asleep, got.seq), ('a', true, Int64.ZERO));

    fake.emit(EventsResponse(chatId: 'a', seq: Int64(4), status: ChatStatus()));
    got = await d.client.getChat(GetChatRequest(chatId: 'a'));
    expect((got.status.asleep, got.seq), (false, Int64(4)));

    await expectLater(
      d.client.getChat(GetChatRequest(chatId: 'gone')),
      throwsA(
        isA<ConnectException>().having((e) => e.code, 'code', Code.notFound),
      ),
    );
    d.dispose(); // its ping timer ends with the test
  });

  testWidgets("KeepSideChat keeps the side chat asked for, its chat's "
      'fork; one not open is refused', (tester) async {
    final fake = FakeDaemon([
      chat('a', 'claude', 'Fix the login'),
      chat('b', 'codex', 'Bump the API'),
    ]);
    final d = await fake.connect(tester);
    final side = await d.client.forkChat(ForkChatRequest(chatId: 'b'));
    expect(fake.sides, {side.chatId: 'b'});
    final kept = await d.client.keepSideChat(
      KeepSideChatRequest(chatId: side.chatId),
    );
    final c = fake.chats.singleWhere((c) => c.id == kept.chatId);
    expect(c.title, 'Bump the API (fork)');
    expect(fake.sides, isEmpty);

    await expectLater(
      d.client.keepSideChat(KeepSideChatRequest(chatId: side.chatId)),
      throwsA(
        isA<ConnectException>().having(
          (e) => e.code,
          'code',
          Code.failedPrecondition,
        ),
      ),
    );
    d.dispose(); // its ping timer ends with the test
  });

  testWidgets('a call in answersEmpty is answered empty', (tester) async {
    final fake = FakeDaemon([chat('a', 'claude', 'Fix the login')]);
    final d = await fake.connect(tester);
    expect(answersEmpty, contains(ListTerminalsRequest));
    final got = await d.client.listTerminals(ListTerminalsRequest(chatId: 'a'));
    expect(got.terminals, isEmpty);
    expect(fake.refused, isEmpty);
    d.dispose(); // its ping timer ends with the test
  });

  testWidgets('a call outside it is refused as Unimplemented and fails the '
      'test, though the app swallowed the error', (tester) async {
    final fake = FakeDaemon([chat('a', 'claude', 'Fix the login')]);
    final d = await fake.connect(tester);
    expect(answersEmpty, isNot(contains(GetGitHubPullRequest)));
    await expectLater(
      d.client.getGitHubPull(GetGitHubPullRequest()),
      throwsA(
        isA<ConnectException>().having(
          (e) => e.code,
          'code',
          Code.unimplemented,
        ),
      ),
    );
    expect(fake.refused, ['GetGitHubPullRequest']);
    expect(
      fake.checkRefused,
      throwsA(
        isA<TestFailure>().having(
          (e) => e.message,
          'message',
          contains('FakeDaemon refused GetGitHubPullRequest'),
        ),
      ),
    );
    fake.refused.clear(); // what the test's end would fail on
    d.dispose(); // its ping timer ends with the test
  });

  testWidgets("GetMemory answers a Mac's footprint; unset, it's refused as "
      "by a daemon that can't read processes", (tester) async {
    final fake = FakeDaemon([chat('a', 'claude', 'Fix the login')]);
    final d = await fake.connect(tester);
    final got = await d.client.getMemory(GetMemoryRequest());
    expect((got.daemon > 0, got.app > 0), (true, true));

    fake.memory = null;
    await expectLater(
      d.client.getMemory(GetMemoryRequest()),
      throwsA(
        isA<ConnectException>().having(
          (e) => e.code,
          'code',
          Code.unimplemented,
        ),
      ),
    );
    expect(fake.refused, isEmpty); // the daemon's own answer, not a gap
    d.dispose(); // its ping timer ends with the test
  });

  testWidgets('ListBranches answers the one worktree of a folder '
      "GetFolderStatus calls git's; any other folder isn't a repository", (
    tester,
  ) async {
    final fake = FakeDaemon([chat('a', 'claude', 'Fix the login')])
      ..answer = (input) => switch (input) {
        GetFolderStatusRequest(folder: '/Users/me/parcel') =>
          GetFolderStatusResponse(git: true, branch: 'fix-login'),
        _ => null,
      };
    final d = await fake.connect(tester);
    final got = await d.client.listBranches(
      ListBranchesRequest(folder: '/Users/me/parcel'),
    );
    expect(
      [for (final b in got.branches) (b.name, b.worktree)],
      [('fix-login', '/Users/me/parcel')],
    );
    expect(
      [for (final w in got.worktrees) (w.path, w.branch, w.main, w.current)],
      [('/Users/me/parcel', 'fix-login', true, true)],
    );

    await expectLater(
      d.client.listBranches(ListBranchesRequest(folder: '/Users/me/nushi')),
      throwsA(
        isA<ConnectException>().having(
          (e) => e.code,
          'code',
          Code.failedPrecondition,
        ),
      ),
    );
    expect(fake.refused, isEmpty);
    d.dispose(); // its ping timer ends with the test
  });

  testWidgets('PlanDeleteChat, RerunGitHubChecks, the uncommitted GetDiff '
      "and a worktree's GetFolderStatus answer as the daemon's", (
    tester,
  ) async {
    const wt = '/Users/me/src/lumen/.worktrees/quiet-heron';
    final fake = FakeDaemon([
      chat('a', 'claude', 'Fix the login')..sessionId = 's-a',
      chat('w', 'claude', 'Quiet heron', folder: wt)
        ..worktree = Worktree(
          repo: '/Users/me/src/lumen',
          path: wt,
          branch: 'nushi/quiet-heron',
          base: 'main',
        ),
    ]);
    final d = await fake.connect(tester);

    // The chat's own session is always in its plan
    // (internal/features/chats/delete.go); a chat it hasn't is refused.
    final plan = await d.client.planDeleteChat(
      PlanDeleteChatRequest(chatId: 'a'),
    );
    expect(
      [for (final s in plan.sessions) (s.sessionId, s.folder)],
      [('s-a', '/Users/me/nushi')],
    );
    await expectLater(
      d.client.planDeleteChat(PlanDeleteChatRequest(chatId: 'gone')),
      throwsA(isA<ConnectException>()),
    );

    // A failed job re-runs its workflow run (internal/githubapi/actions.go).
    final rerun = await d.client.rerunGitHubChecks(
      RerunGitHubChecksRequest(jobs: [Int64(7)]),
    );
    expect(rerun.runs, 1);

    // The uncommitted changes come with the index's state, 32 hex digits.
    final diff = await d.client.getDiff(GetDiffRequest(folder: wt));
    expect(diff.index, matches(RegExp(r'^[0-9a-f]{32}$')));

    // A worktree chat's folder is in git, on its branch.
    final status = await d.client.getFolderStatus(
      GetFolderStatusRequest(folder: wt),
    );
    expect((status.git, status.branch), (true, 'nushi/quiet-heron'));
    final outside = await d.client.getFolderStatus(
      GetFolderStatusRequest(folder: '/Users/me/nushi'),
    );
    expect(outside.git, isFalse);
    expect(fake.refused, isEmpty);
    d.dispose(); // its ping timer ends with the test
  });

  testWidgets('a stream nobody answers is refused and fails the test; a '
      'file not in files is watched as missing', (tester) async {
    final fake = FakeDaemon([chat('a', 'claude', 'Fix the login')]);
    final d = await fake.connect(tester);
    final sent = <WatchChatFileResponse>[];
    final watch = d.client
        .watchChatFile(WatchChatFileRequest(chatId: 'a', path: 'NOTES.md'))
        .listen(sent.add);
    await tester.pump();
    expect([for (final m in sent) m.missing], [true]);
    unawaited(watch.cancel());
    await tester.pump();
    expect(fake.refused, isEmpty);

    Object? failed;
    d.client
        .attachTerminal(AttachTerminalRequest())
        .listen((_) {}, onError: (Object e) => failed = e);
    await tester.pump();
    expect(
      failed,
      isA<ConnectException>().having((e) => e.code, 'code', Code.unimplemented),
    );
    expect(fake.refused, ['AttachTerminalRequest']);
    fake.refused.clear(); // what the test's end would fail on
    d.dispose(); // its ping timer ends with the test
  });
  testWidgets('FindChatPull sends every pull request of the chat, its '
      'primary first, as the daemon does', (tester) async {
    GitHubLink pr(int n) =>
        GitHubLink(host: 'github.com', repo: 'o/r', number: n, pull: true);
    final fake = FakeDaemon([
      chat('a', 'claude', 'Fix the login')..pull = pr(1),
      chat('b', 'claude', 'Fix the logout')
        ..pull = pr(2)
        ..pulls.addAll([pr(2), pr(3)]),
    ]);
    final d = await fake.connect(tester);
    List<int> numbers(FindChatPullResponse r) => [
      r.pull.number,
      for (final p in r.pulls) p.number,
    ];
    // The fake's own answer: a chat naming only its pull request.
    var got = await d.client.findChatPull(FindChatPullRequest(chatId: 'a'));
    expect(numbers(got), [1, 1]);
    // A test's answer naming the primary alone keeps the chat's others.
    fake.on(
      (input) => input is FindChatPullRequest && input.chatId == 'b'
          ? FindChatPullResponse(pull: pr(2))
          : null,
    );
    got = await d.client.findChatPull(FindChatPullRequest(chatId: 'b'));
    expect(numbers(got), [2, 2, 3]);
    d.dispose(); // its ping timer ends with the test
  });
}
