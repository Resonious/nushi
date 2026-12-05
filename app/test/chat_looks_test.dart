import 'dart:convert';

import 'package:diff_view/diff_view.dart' show PaneSide;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/changes_place.dart';
import 'package:nushi/changes/diff_places.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/chat_looks.dart';
import 'package:nushi/chats/chat_panes.dart' show ChatPanes;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/files/folder_tree.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show GitHubRef;
import 'package:nushi/github/pulls/github_pull.dart';
import 'package:nushi/github/pulls/pull_lights.dart' show PullSection;
import 'package:nushi/github/pulls/pull_tabs_kept.dart';
import 'package:nushi/settings/settings.dart';

import 'fake_web_views.dart';
import 'harness.dart';
import 'panes_app.dart';

// Each chat comes back as it was left after a relaunch (ADR 0027's
// amendment of 2026-12-02): its tab, its panes, its terminal tab, the
// Files tree's open folders and each pull request's tab.

/// The app going to the back, as before an update quits it: what's kept
/// is saved then.
Future<void> _toTheBack(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  await tester.pump();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

/// Quits [d] and launches the panes' app again, the prefs read from
/// `app.json` as a new launch reads them.
Future<Daemon> _relaunch(
  WidgetTester tester,
  Daemon d, {
  bool withSubagent = true,
}) async {
  await closeView(tester, d);
  final saved = readSaved();
  chatLooks.readFrom(saved);
  pullTabs.readFrom(saved);
  final (again, _) = await panesApp(
    tester,
    width: 1700,
    terminal: true,
    items: [
      for (final it in panesItems)
        if (withSubagent || it.id != 'a') it,
    ],
  );
  return again;
}

void main() {
  testWidgets('a chat comes back on its tab, with its browser tabs, '
      'terminal tab and open folders', (tester) async {
    var (d, _) = await panesApp(tester, width: 1700, terminal: true);
    final c = d.chats['c']!
      ..openBrowserTab('http://localhost:3000/garden')
      ..openBrowserTab('http://localhost:3001/bakery');
    c
      ..browser.showTab(c.browser.tabs.value.first)
      ..sideHidden.value = true
      ..tab.value = ChatTab.changes;
    folderTreeOf(c).setOpen('auth', open: true);
    // As the Changes view notes the file picked.
    noteChanges(c, 'auth/redirect.go', const [], null, null);
    await tester.pumpAndSettle();
    await _toTheBack(tester);

    d = await _relaunch(tester, d);
    final again = d.chats['c']!;
    expect(again.tab.value, ChatTab.changes);
    expect(again.sideHidden.value, isTrue);
    expect(
      [for (final t in again.browser.tabs.value) t.address.value],
      ['http://localhost:3000/garden', 'http://localhost:3001/bakery'],
    );
    expect(
      again.browser.shown.value?.address.value,
      'http://localhost:3000/garden',
    );
    expect(d.terminals.active['c'], 't');
    expect(folderTreeOf(again).open, {'auth'});
    expect(changesOf(again)?.file, 'auth/redirect.go');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a subagent’s pane comes back while its call is there', (
    tester,
  ) async {
    var (d, _) = await panesApp(tester, width: 1700);
    d.chats['c']!.pane.value = 'a';
    await tester.pumpAndSettle();
    await _toTheBack(tester);

    d = await _relaunch(tester, d);
    expect(d.chats['c']!.pane.value, 'a');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a subagent’s pane whose call is gone stays shut', (
    tester,
  ) async {
    var (d, _) = await panesApp(tester, width: 1700);
    d.chats['c']!.pane.value = 'a';
    await tester.pumpAndSettle();
    await _toTheBack(tester);

    d = await _relaunch(tester, d, withSubagent: false);
    expect(d.chats['c']!.pane.value, isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a side pane expanded over the chat comes back expanded', (
    tester,
  ) async {
    fakeWebViews().embedded = false; // no web view in a test
    var (d, _) = await panesApp(tester, width: 1700);
    d.chats['c']!.openBrowserTab('http://localhost:3000/garden');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Expand'));
    await tester.pumpAndSettle();
    expect(d.chats['c']!.covered, ChatPanes.browser.name);
    await _toTheBack(tester);

    d = await _relaunch(tester, d);
    expect(d.chats['c']!.covered, ChatPanes.browser.name);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a chat as it opens at first keeps nothing', (tester) async {
    final (d, _) = await panesApp(tester, width: 1700);
    await _toTheBack(tester);
    expect(chatLooks.value, isEmpty);
    expect(readSaved()['chatLooks'] ?? const {}, isEmpty);
    await closeView(tester, d);
  }, variant: onMac);

  test('a pull request’s tab is kept, the last 50', () {
    for (var n = 1; n <= 60; n++) {
      openPullAt(
        GitHubRef(host: 'github.com', repo: 'garden/beds', number: n),
        PullSection.checks,
      );
    }
    expect(pullTabs.value, hasLength(pullTabsKept));
    expect(pullTabs.value['github.com garden/beds 60'], 'checks');
    expect(pullTabs.value.containsKey('github.com garden/beds 10'), isFalse);
  });

  test('a pull request’s folds: bad data ignored, each bounded', () {
    expect(PullFolds.read('wrong'), isNull);
    expect(PullFolds.read({'opened': 'FAIL', 'folded': 7}), isNull);
    expect(PullFolds.read({'opened': <Object?>[]}), isNull);
    final long = 'x' * (PullFile.longest + 1);
    expect(
      PullFolds.read({
        'opened': ['a.go', 3, '', long, null],
        'folded': [for (var i = 0; i <= PullFolds.most; i++) 'f$i'],
      }),
      PullFolds(
        opened: const ['a.go'],
        folded: [for (var i = 1; i <= PullFolds.most; i++) 'f$i'],
      ),
    );
    for (var n = 1; n <= 60; n++) {
      keepPullFolds('github.com garden/beds $n', {'a.go'}, {'b.go'});
    }
    expect(pullFolds.value, hasLength(pullTabsKept));
    expect(pullFolds.value.containsKey('github.com garden/beds 10'), isFalse);
    // None left by hand: none kept.
    keepPullFolds('github.com garden/beds 60', {}, {});
    expect(pullFolds.value.containsKey('github.com garden/beds 60'), isFalse);
    // Every one at its most stays under the bytes' bound.
    final most = {for (var i = 0; i < PullFolds.most; i++) 'x' * 200 + '$i'};
    for (var n = 1; n <= 10; n++) {
      keepPullFolds('github.com garden/beds $n', most, most);
    }
    expect(
      utf8
          .encode(
            jsonEncode({
              for (final MapEntry(:key, :value) in pullFolds.value.entries)
                key: value.json,
            }),
          )
          .length,
      lessThanOrEqualTo(PullFolds.bytes),
    );
    // Each one keeps its last changed, within its own bound.
    final last = pullFolds.value['github.com garden/beds 10']!;
    expect(last.folded.last, most.last);
    expect(
      utf8.encode(jsonEncode(last.json)).length,
      lessThanOrEqualTo(PullFolds.oneBytes + 32),
    );
    expect(pullFolds.value.keys.last, 'github.com garden/beds 10');
  });

  test('500 chats’ worth stays under its bound, the last changed kept', () {
    final long = 'x' * ChatLook.longest;
    final full = ChatLook(
      tab: ChatTab.pull,
      pane: long,
      browser: List.filled(ChatLook.tabs, 'http://localhost/$long'),
      browserAt: 0,
      terminal: long,
      changes: ChangesPlace(
        file: long,
        first: long,
        last: long,
        worktree: long,
        worktreeScope: long,
        diff: const DiffPlace(PaneSide.neu, DiffPlace.most, -12.5),
      ),
      folders: List.filled(ChatLook.mostFolders, long),
    );
    final read = ChatLook.read(full.json)!;
    // An address over the longest isn't kept.
    expect(read.browser, isEmpty);
    expect(read.folders, hasLength(ChatLook.mostFolders));
    expect(read.changes, full.changes);
    final many = {for (var i = 0; i < 500; i++) 'chat$i': read};
    final kept = lastOf(
      many,
      most: ChatLook.chats,
      bytes: ChatLook.bytes,
      json: (l) => l.json,
    );
    expect(kept.keys.last, 'chat499');
    expect(kept.length, lessThanOrEqualTo(ChatLook.chats));
    final size = utf8.encode(
      jsonEncode({for (final e in kept.entries) e.key: e.value.json}),
    );
    expect(size.length, lessThanOrEqualTo(ChatLook.bytes));
    // Small looks: the count bounds them.
    const small = ChatLook(tab: ChatTab.changes);
    expect(
      lastOf(
        {for (var i = 0; i < 500; i++) 'chat$i': small},
        most: ChatLook.chats,
        bytes: ChatLook.bytes,
        json: (l) => l.json,
      ),
      hasLength(ChatLook.chats),
    );
  });
}
