import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/panel_widgets.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/pulls/pull_rows.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/worktrees/cleanup_parts.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'pull_fixture.dart';

// Clean up… opens its dialog in the press's frame, from what the row
// already has, never waiting on a read of GitHub (2026-12-02: a press
// that shows nothing while it works). The pull request is read
// whole behind the open dialog, for a fork's owner only.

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

/// GetGitHubPull's answers: the fake's own until [on], then [read]'s,
/// which the test gives when it likes.
class _Held {
  bool on = false;
  final read = Completer<GetGitHubPullResponse>();
}

late _Held _held;

/// The app on a worktree chat whose pull request is [state] ([whole]),
/// the details panel shown and the Pull request tab not open (nothing
/// holds it whole).
Future<(Daemon, FakeDaemon)> _open(
  WidgetTester tester,
  String state, {
  GitHubPull? whole,
}) {
  final held = _held = _Held();
  return openPullTab(
    tester,
    (whole ?? fixturePull())..item.state = state,
    details: true,
    open: false,
    worktree: _wt,
    size: const Size(1160, 760),
    more: (input) => switch (input) {
      GetCleanUpRequest() => GetCleanUpResponse(
        worktree: _wt,
        state: WorktreeState(commits: 1),
      ),
      GetGitHubPullRequest() when held.on => held.read.future,
      _ => null,
    },
  );
}

/// [press] done, the next frame drawn and no time passed, its read of
/// GitHub unanswered: the dialog is up. Then the read answers.
Future<void> _opensAtOnce(
  WidgetTester tester,
  Future<void> Function() press, {
  bool menu = false,
}) async {
  _held.on = true;
  await press();
  await tester.pump();
  // A menu's pick runs a frame after the tap, as Flutter's menus do.
  if (menu) await tester.pump();
  expect(find.text('Clean up after #537'), findsOneWidget);
  expect(_held.read.isCompleted, isFalse);
  _held.read.complete(GetGitHubPullResponse(pull: fixturePull()));
  await tester.pumpAndSettle();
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
    final (d, _) = await _open(tester, 'merged');
    await _opensAtOnce(
      tester,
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
    final (d, _) = await _open(tester, 'closed');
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
      () => tester.tap(find.text('Clean up…').last),
      menu: true,
    );
    // A closed one's branch on GitHub starts unticked; its local branch
    // has a commit main lacks, so it does too.
    expect(_ticks(tester), [true, false, false, true]);
    d.dispose();
  }, variant: onMac);

  testWidgets("the folded widget's link opens it at once", (tester) async {
    final (d, _) = await _open(tester, 'merged');
    collapsedWidgets.value = {'Pull request'};
    await tester.pumpAndSettle();
    await _opensAtOnce(
      tester,
      () => tester.tap(find.widgetWithText(LinkText, 'Clean up…')),
    );
    expect(_ticks(tester), [true, true, true, true]);
    d.dispose();
  }, variant: onMac);

  testWidgets("the chat's ⋯ opens it at once, from the row's item", (
    tester,
  ) async {
    final (d, _) = await _open(tester, 'merged');
    await tester.tap(find.byTooltip('Chat menu').first);
    await tester.pumpAndSettle();
    await _opensAtOnce(
      tester,
      // The menu's row, over the widget's pill.
      () => tester.tap(find.text('Clean up…').hitTestable().first),
      menu: true,
    );
    expect(_ticks(tester), [true, true, true, true]);
    d.dispose();
  }, variant: onMac);

  // A fork's pull request: its row's item names the branch alone, and the
  // read behind the dialog adds its owner.
  GitHubPull fork() => fixturePull()
    ..crossRepo = true
    ..headRepo = 'fern-club/greenhouse';
  final branch = fixturePull().head;
  final named = 'fern-club/greenhouse:$branch';

  testWidgets("a fork's branch gains its owner when the read answers, and "
      'nothing else changes', (tester) async {
    final (d, _) = await _open(tester, 'merged', whole: fork());
    _held.on = true;
    await tester.tap(_inPull(find.text('Clean up…')));
    await tester.pump();
    expect(find.text('Clean up after #537'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text(branch), findsOneWidget);
    final ticks = _ticks(tester);
    final rows = find.byType(CleanUpChoice);
    final count = rows.evaluate().length;
    final row = find.widgetWithText(
      CleanUpChoice,
      'Delete the branch on GitHub',
    );
    final before = tester.getRect(row);
    _held.read.complete(
      GetGitHubPullResponse(pull: fork()..item.state = 'merged'),
    );
    await tester.pumpAndSettle();
    expect(find.text(named), findsOneWidget);
    expect(find.text(branch), findsNothing);
    expect(_ticks(tester), ticks);
    expect(rows.evaluate().length, count);
    expect(tester.getRect(row), before);
    d.dispose();
  }, variant: onMac);

  testWidgets('a read that fails leaves the branch alone and says nothing', (
    tester,
  ) async {
    final (d, _) = await _open(tester, 'merged', whole: fork());
    _held.on = true;
    await tester.tap(_inPull(find.text('Clean up…')));
    await tester.pump();
    expect(find.text('Clean up after #537'), findsOneWidget);
    await tester.pumpAndSettle();
    final ticks = _ticks(tester);
    _held.read.completeError(StateError('The greenhouse is offline'));
    await tester.pumpAndSettle();
    expect(find.text(branch), findsOneWidget);
    expect(find.textContaining('offline'), findsNothing);
    expect(find.byType(ToastLine), findsNothing);
    expect(_ticks(tester), ticks);
    d.dispose();
  }, variant: onMac);

  testWidgets('a read that answers after the dialog closed changes nothing', (
    tester,
  ) async {
    final (d, _) = await _open(tester, 'merged', whole: fork());
    _held.on = true;
    await tester.tap(_inPull(find.text('Clean up…')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    _held.read.complete(GetGitHubPullResponse(pull: fork()));
    await tester.pumpAndSettle();
    expect(find.text('Clean up after #537'), findsNothing);
    expect(tester.takeException(), isNull);
    d.dispose();
  }, variant: onMac);
}
