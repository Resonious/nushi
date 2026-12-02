import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/panel_widgets.dart';
import 'package:nushi/pull_rows.dart';
import 'package:nushi/settings.dart';
import 'package:nushi/widgets.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'pull_fixture.dart';

// Clean up… opens its dialog in the press's frame, from what the row
// already has: no read of GitHub first (the owner, 2026-12-02: a press
// that shows nothing while it works).

final _wt = Worktree(
  repo: '/Users/me/greenhouse',
  path: '/Users/me/greenhouse/.worktrees/water-the-ferns',
  branch: 'water-the-ferns',
  base: 'main',
);

Finder get _pull => find.ancestor(
  of: find.text('Pull request').last,
  matching: find.byType(PanelWidget),
);

Finder _inPull(Finder f) => find.descendant(of: _pull, matching: f);

/// The app on a worktree chat whose pull request is [state], the details
/// panel shown and the Pull request tab not open (nothing holds it whole).
Future<(Daemon, FakeDaemon)> _open(WidgetTester tester, String state) =>
    openPullTab(
      tester,
      fixturePull()..item.state = state,
      details: true,
      open: false,
      worktree: _wt,
      size: const Size(1160, 760),
      more: (input) => switch (input) {
        GetCleanUpRequest() => GetCleanUpResponse(
          worktree: _wt,
          state: WorktreeState(commits: 1),
        ),
        _ => null,
      },
    );

/// [press] done, the next frame drawn and no time passed: the dialog is
/// up, and nothing asked GitHub for the pull request.
Future<void> _opensAtOnce(
  WidgetTester tester,
  FakeDaemon fake,
  Future<void> Function() press, {
  bool menu = false,
}) async {
  fake.calls.clear();
  await press();
  await tester.pump();
  // A menu's pick runs a frame after the tap, as Flutter's menus do.
  if (menu) await tester.pump();
  expect(find.text('Clean up after #537'), findsOneWidget);
  expect(fake.calls.whereType<GetGitHubPullRequest>(), isEmpty);
  await tester.pumpAndSettle();
  expect(fake.calls.whereType<GetGitHubPullRequest>(), isEmpty);
}

/// Each box's tick, in order.
List<bool?> _ticks(WidgetTester tester) => [
  for (final b in tester.widgetList<Checkbox>(find.byType(Checkbox))) b.value,
];

void main() {
  setUpAll(loadFonts);

  testWidgets("merged: the row's pill opens it at once, with its ticks", (
    tester,
  ) async {
    final (d, fake) = await _open(tester, 'merged');
    await _opensAtOnce(
      tester,
      fake,
      () => tester.tap(_inPull(find.text('Clean up…'))),
    );
    // The worktree, the local branch, the branch on GitHub and archiving.
    expect(_ticks(tester), [true, true, true, true]);
    expect(find.text('Delete the branch on GitHub'), findsOneWidget);
    expect(find.text(fixturePull().head), findsOneWidget);
    d.dispose();
  }, variant: onMac);

  testWidgets("closed: the row's ⋯ opens it at once, with its ticks", (
    tester,
  ) async {
    final (d, fake) = await _open(tester, 'closed');
    await tester.tap(
      _inPull(
        find.descendant(
          of: find.byType(PullRow),
          matching: find.byTooltip('Pull request'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _opensAtOnce(
      tester,
      fake,
      () => tester.tap(find.text('Clean up…').last),
      menu: true,
    );
    // A closed one's branch on GitHub starts unticked; its local branch
    // has a commit main lacks, so it does too.
    expect(_ticks(tester), [true, false, false, true]);
    d.dispose();
  }, variant: onMac);

  testWidgets("the folded widget's link opens it at once", (tester) async {
    final (d, fake) = await _open(tester, 'merged');
    collapsedWidgets.value = {'Pull request'};
    await tester.pumpAndSettle();
    await _opensAtOnce(
      tester,
      fake,
      () => tester.tap(find.widgetWithText(LinkText, 'Clean up…')),
    );
    expect(_ticks(tester), [true, true, true, true]);
    d.dispose();
  }, variant: onMac);

  testWidgets("the chat's ⋯ opens it at once, from the row's item", (
    tester,
  ) async {
    final (d, fake) = await _open(tester, 'merged');
    await tester.tap(find.byTooltip('Chat menu').first);
    await tester.pumpAndSettle();
    await _opensAtOnce(
      tester,
      fake,
      // The menu's row, over the widget's pill.
      () => tester.tap(find.text('Clean up…').hitTestable().first),
      menu: true,
    );
    expect(_ticks(tester), [true, true, true, true]);
    d.dispose();
  }, variant: onMac);
}
