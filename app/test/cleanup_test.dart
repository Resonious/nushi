import 'package:fixnum/fixnum.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/panel_widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/pulls/pull_rows.dart';
import 'package:nushi/main.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/worktrees/cleanup_job.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'pull_fixture.dart';

final _wt = Worktree(
  repo: '/Users/me/tally',
  path: '/Users/me/tally/.worktrees/export-in-site-zone',
  branch: 'export-in-site-zone',
  base: 'main',
);

GitHubPull _merged() => fixturePull()..item.state = 'merged';

GetCleanUpResponse _clean({
  int changed = 0,
  int commits = 1,
  int ignored = 0,
}) => GetCleanUpResponse(
  worktree: _wt,
  state: WorktreeState(changed: changed, commits: commits, ignored: ignored),
  changes: [
    if (changed > 0) 'M tests/export/test_dst.py',
    if (changed > 1) '?? scratch/lima_rows.csv',
  ],
);

Finder get _pull => find.ancestor(
  of: find.text('Pull request').last,
  matching: find.byType(PanelWidget),
);

Finder _inPull(Finder f) => find.descendant(of: _pull, matching: f);

/// The app on the chat of [pull] in its worktree, the details panel shown;
/// GetCleanUp answers [u]; the calls are in the fake's.
Future<(Daemon, FakeDaemon)> _open(
  WidgetTester tester, {
  GitHubPull? pull,
  GetCleanUpResponse? u,
  bool busy = false,
  Brightness brightness = Brightness.dark,
  Object? Function(Object input)? more,
}) async {
  final r = await openPullTab(
    tester,
    pull ?? _merged(),
    details: true,
    open: false,
    worktree: _wt,
    busy: busy,
    brightness: brightness,
    size: const Size(1160, 760),
    more: (input) =>
        more?.call(input) ??
        switch (input) {
          GetCleanUpRequest() => u ?? _clean(),
          DeleteGitHubBranchRequest() => DeleteGitHubBranchResponse(
            deleted: true,
          ),
          _ => null,
        },
  );
  if (busy) {
    r.$2.emit(
      EventsResponse(
        chatId: 'c',
        seq: Int64(1000),
        status: ChatStatus(busy: true, started: Int64(1)),
      ),
    );
    await _pump(tester);
  }
  return r;
}

/// [text] is drawn in the theme's warning ink, as the Delete dialog's
/// losses are: a loss must be unmistakable in both.
void _inWarning(WidgetTester tester, String text) {
  final f = find.text(text);
  final t = NushiTheme.of(tester.element(f)).t;
  expect(tester.widget<Text>(f).style?.color, t.crashed);
}

/// Opens Clean up… from the pull request row's ⋯, as for one that
/// closed unmerged, whose row has no cue for it.
Future<void> _openFromMenu(WidgetTester tester) async {
  await tester.tap(
    _inPull(
      find.descendant(
        of: find.byType(PullRow),
        matching: find.byTooltip('Pull request'),
      ),
    ),
  );
  await _pump(tester);
  await tester.tap(find.text('Clean up…').last);
  await _pump(tester);
}

/// The view settled.
Future<void> _pump(WidgetTester tester) => tester.pumpAndSettle();

void main() {
  setUpAll(loadFonts);

  testWidgets("merged: the row's cue offers Clean up…, and its ⋯ has it", (
    tester,
  ) async {
    final (d, _) = await _open(tester);
    expect(
      _inPull(find.textContaining('merged into main', findRichText: true)),
      findsOneWidget,
    );
    expect(_inPull(find.text('Clean up…')), findsOneWidget);
    await tester.tap(
      _inPull(
        find.descendant(
          of: find.byType(PullRow),
          matching: find.byTooltip('Pull request'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Clean up…'), findsNWidgets(2)); // the menu's too
    d.dispose();
  }, variant: onMac);

  testWidgets('nothing in the way: all ticked; it runs, then offers the undo', (
    tester,
  ) async {
    final (d, fake) = await _open(tester);
    await tester.tap(_inPull(find.text('Clean up…')));
    await tester.pumpAndSettle();
    expect(find.text('Clean up after #537'), findsOneWidget);
    expect(find.text('.worktrees/export-in-site-zone, clean'), findsOneWidget);
    expect(
      find.text(
        "Squash-merged, so git can't tell. GitHub says #537 merged it.",
      ),
      findsOneWidget,
    );
    final boxes = tester.widgetList<Checkbox>(find.byType(Checkbox));
    expect(boxes.map((b) => b.value), [true, true, true, true]);
    await tester.tap(find.text('Clean up'));
    await tester.pumpAndSettle();
    final calls = fake.calls.where(
      (c) =>
          c is DeleteGitHubBranchRequest ||
          c is ArchiveChatRequest ||
          c is RemoveChatWorktreeRequest ||
          c is DeleteChatBranchRequest,
    );
    expect(calls.map((c) => c.runtimeType), [
      DeleteGitHubBranchRequest,
      ArchiveChatRequest,
      RemoveChatWorktreeRequest,
      DeleteChatBranchRequest,
    ]);
    expect(
      fake.calls.whereType<RemoveChatWorktreeRequest>().single.force,
      isFalse,
    );
    // Its commits are a squash merge's: deleted with force.
    expect(
      fake.calls.whereType<DeleteChatBranchRequest>().single.force,
      isTrue,
    );
    expect(
      fake.calls.whereType<DeleteGitHubBranchRequest>().single.ref.number,
      537,
    );
    expect(_inPull(find.text('Branch deleted on GitHub')), findsOneWidget);
    expect(_inPull(find.text('Worktree deleted')), findsOneWidget);
    await tester.tap(_inPull(find.text('Restore branch')));
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<RestoreGitHubBranchRequest>(), hasLength(1));
    expect(_inPull(find.text('Branch restored on GitHub')), findsOneWidget);
    d.dispose();
  }, variant: onMac);

  testWidgets('a dirty worktree starts unticked; ticking it names the loss '
      'and forces; the branch waits for its worktree', (tester) async {
    final (d, fake) = await _open(tester, u: _clean(changed: 2));
    await tester.tap(_inPull(find.text('Clean up…')));
    await tester.pumpAndSettle();
    expect(find.text('2 uncommitted files would be lost.'), findsOneWidget);
    expect(find.text('M tests/export/test_dst.py'), findsOneWidget);
    expect(
      find.text("The worktree you're keeping has it checked out."),
      findsOneWidget,
    );
    var boxes = tester.widgetList<Checkbox>(find.byType(Checkbox)).toList();
    expect(boxes.map((b) => b.value), [false, false, true, true]);
    expect(boxes[1].onChanged, isNull); // the branch: not while it stays
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.text('Clean up, losing 2 files'), findsOneWidget);
    boxes = tester.widgetList<Checkbox>(find.byType(Checkbox)).toList();
    expect(boxes[1].onChanged, isNotNull);
    await tester.tap(find.text('Clean up, losing 2 files'));
    await tester.pumpAndSettle();
    expect(
      fake.calls.whereType<RemoveChatWorktreeRequest>().single.force,
      isTrue,
    );
    d.dispose();
  }, variant: onMac);

  testWidgets('Cancel has the focus, ticking a loss or not: Enter cleans '
      'nothing up', (tester) async {
    final (d, fake) = await _open(tester, u: _clean(changed: 2));
    await tester.tap(_inPull(find.text('Clean up…')));
    await tester.pumpAndSettle();
    expect(focusedButton(tester), 'Cancel');
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.text('Clean up, losing 2 files'), findsOneWidget);
    expect(focusedButton(tester), isNot('Clean up, losing 2 files'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<RemoveChatWorktreeRequest>(), isEmpty);
    d.dispose();
  }, variant: onMac);

  testWidgets('ignored files start it unticked; ticking it names them and '
      'forces', (tester) async {
    final (d, fake) = await _open(tester, u: _clean(ignored: 3));
    await tester.tap(_inPull(find.text('Clean up…')));
    await tester.pumpAndSettle();
    expect(
      find.text('3 ignored files or folders would be lost.'),
      findsOneWidget,
    );
    _inWarning(tester, '3 ignored files or folders would be lost.');
    final boxes = tester.widgetList<Checkbox>(find.byType(Checkbox)).toList();
    expect(boxes.first.value, isFalse);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clean up, losing 3 ignored files'));
    await tester.pumpAndSettle();
    expect(
      fake.calls.whereType<RemoveChatWorktreeRequest>().single.force,
      isTrue,
    );
    d.dispose();
  }, variant: onMac);

  testWidgets("commits the base doesn't have say they would be lost, as "
      "Delete's do", (tester) async {
    final (d, _) = await _open(
      tester,
      pull: fixturePull()..item.state = 'closed',
      u: _clean(commits: 2),
    );
    await _openFromMenu(tester);
    expect(
      find.text("2 commits that main doesn't have would be lost."),
      findsOneWidget,
    );
    _inWarning(tester, "2 commits that main doesn't have would be lost.");
    d.dispose();
  }, variant: onMac);

  // The dialog whole, to look at (`make renders`): a dirty worktree's
  // warning and the mid-turn choice over its rows.
  for (final b in renderThemes) {
    testWidgets('the dialog, dirty and mid-turn, ${b.name}', (tester) async {
      final (d, _) = await _open(
        tester,
        u: _clean(changed: 2),
        busy: true,
        brightness: b,
      );
      await tester.tap(_inPull(find.text('Clean up…')));
      await _pump(tester);
      expect(find.text('Claude is mid-turn here.'), findsOneWidget);
      expect(find.text('2 uncommitted files would be lost.'), findsOneWidget);
      await render(
        tester,
        find.byType(NushiApp),
        'cleanup_dialog_1160_${b.name}',
      );
      d.dispose();
    }, variant: onMac);
  }

  // Ignored files and unmerged commits ticked away, beside the Delete
  // dialog's words and warning ink.
  for (final b in Brightness.values) {
    for (final width in [1700.0, 720.0]) {
      renderTest('the dialog losing ignored files and commits, '
          '${width.round()} wide, ${b.name}', (tester) async {
        final (d, _) = await _open(
          tester,
          pull: fixturePull()..item.state = 'closed',
          u: _clean(ignored: 3, commits: 2),
          brightness: b,
        );
        await _openFromMenu(tester);
        await tester.tap(find.byType(Checkbox).first);
        // The window then narrowed or widened under the open dialog: the
        // pull request's pane, which opens it, needs room of its own.
        viewport(tester, Size(width, 760), brightness: b);
        await _pump(tester);
        await render(
          tester,
          find.byType(NushiApp),
          'cleanup_loss_${width.round()}_${b.name}',
        );
        d.dispose();
      }, variant: onMac);
    }
  }

  testWidgets('mid-turn: it waits for the turn to end, then cleans up', (
    tester,
  ) async {
    final (d, fake) = await _open(tester, busy: true);
    await tester.tap(_inPull(find.text('Clean up…')));
    await _pump(tester);
    expect(find.text('Claude is mid-turn here.'), findsOneWidget);
    await tester.tap(find.text('Clean up when done'));
    await _pump(tester);
    expect(_inPull(find.text('Waiting for the turn to end…')), findsOneWidget);
    expect(fake.calls.whereType<ArchiveChatRequest>(), isEmpty);
    // Another asked for meanwhile (the ⋯ menu, say) does nothing.
    final job = CleanUpJob.of(d.chats['c']!);
    await job.run(d, (
      archive: true,
      worktree: false,
      force: false,
      branch: false,
      forceBranch: false,
      remote: false,
      stopTurn: false,
    ), null);
    expect(job.waiting, isTrue);
    fake.emit(
      EventsResponse(chatId: 'c', seq: Int64(1001), status: ChatStatus()),
    );
    await _pump(tester);
    expect(fake.calls.whereType<ArchiveChatRequest>(), hasLength(1));
    expect(_inPull(find.text('Chat archived')), findsOneWidget);
    expect(job.finished, isTrue);
    d.dispose();
  }, variant: onMac);

  testWidgets("mid-turn, a stop the daemon refuses: it says so and isn't "
      'left waiting', (tester) async {
    var stops = 0;
    final (d, fake) = await _open(
      tester,
      busy: true,
      more: (input) => input is CancelTurnRequest
          ? throw Exception('no such turn ${++stops}')
          : null,
    );
    await tester.tap(_inPull(find.text('Clean up…')));
    await _pump(tester);
    await tester.tap(find.text('Stop the turn, clean up now'));
    await _pump(tester);
    await tester.tap(find.text('Clean up'));
    await _pump(tester);
    expect(stops, 1);
    expect(
      _inPull(find.textContaining("The turn didn't stop")),
      findsOneWidget,
    );
    expect(_inPull(find.text('Waiting for the turn to end…')), findsNothing);
    final job = CleanUpJob.of(d.chats['c']!);
    expect((job.running, job.finished), (false, true));
    expect(fake.calls.whereType<ArchiveChatRequest>(), isEmpty);
    d.dispose();
  }, variant: onMac);

  testWidgets("mid-turn, a stop that doesn't end the turn in 20 s: it says "
      'so', (tester) async {
    final (d, fake) = await _open(tester, busy: true);
    await tester.tap(_inPull(find.text('Clean up…')));
    await _pump(tester);
    await tester.tap(find.text('Stop the turn, clean up now'));
    await _pump(tester);
    await tester.tap(find.text('Clean up'));
    await _pump(tester);
    expect(fake.calls.whereType<CancelTurnRequest>(), hasLength(1));
    expect(_inPull(find.text('Waiting for the turn to end…')), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    await _pump(tester);
    expect(
      _inPull(find.textContaining("The turn didn't stop")),
      findsOneWidget,
    );
    expect(_inPull(find.text('Waiting for the turn to end…')), findsNothing);
    final job = CleanUpJob.of(d.chats['c']!);
    expect((job.running, job.finished), (false, true));
    expect(fake.calls.whereType<ArchiveChatRequest>(), isEmpty);
    d.dispose();
  }, variant: onMac);

  testWidgets("the chat's ⋯ has Clean up… for a worktree chat", (tester) async {
    final (d, _) = await _open(tester);
    // The pull request widget's cue has one already.
    expect(find.text('Clean up…'), findsOne);
    await tester.tap(find.byTooltip('Chat menu').first);
    await tester.pumpAndSettle();
    expect(find.text('Clean up…'), findsNWidgets(2)); // the menu's too
    d.dispose();
  }, variant: onMac);

  for (final (name, brightness) in [
    ('dark', Brightness.dark),
    ('light', Brightness.light),
  ]) {
    testWidgets('the widget once cleaned up, $name', (tester) async {
      final (d, fake) = await _open(tester, brightness: brightness);
      await tester.tap(_inPull(find.text('Clean up…')));
      await tester.pumpAndSettle();
      // Keep the worktree and its branch.
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clean up'));
      await tester.pumpAndSettle();
      fake.emit(
        EventsResponse(
          chatId: 'c',
          chat: chat('c', 'claude', "Export dates in each site's zone")
            ..archived = true
            ..worktree = _wt
            ..folder = _wt.path
            ..pull = fixtureLink,
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        _pull,
        matchesGoldenFile('goldens/cleanup_done_$name.png'),
      );
      d.dispose();
    }, variant: onMac);
  }
}
