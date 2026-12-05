import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/actions/palette.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/jira/jira_issue.dart';
import 'package:nushi/jira/jira_tasks.dart';
import 'package:nushi/jira/jira_view.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'jira_fixture.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('my open issues by status; the keys pick, ⏎ the details, '
      'Esc back', (tester) async {
    final (_, d) = await openView(tester);
    // To Do before In Progress before Done, whatever Jira's order.
    final rows = [
      for (final k in ['ACME-9', 'ACME-12', 'ACME-3'])
        tester.getTopLeft(find.text(k)).dy,
    ];
    expect(rows, orderedEquals([...rows]..sort()));
    expect(find.text('To Do  1'), findsOneWidget);
    expect(find.byType(JiraIssuePane), findsNothing); // a list, no details
    // Its close names Esc, as Settings' and GitHub's do (UX review, 22).
    expect(find.byTooltip('Close\u2002Esc'), findsOne);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(shown(tester), 'ACME-12');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(JiraIssuePane), findsNothing);
    await tester.tap(find.text('Write the release notes'));
    await tester.pumpAndSettle();
    expect(shown(tester), 'ACME-3');
    await tester.tap(find.byTooltip('The list\u2002Esc'));
    await tester.pumpAndSettle();
    expect(find.text('Write the release notes'), findsOneWidget);
    // ⌘⏎: the selected row's Start work, its folders.
    await press(tester, LogicalKeyboardKey.enter, cmd: true);
    expect(
      find.textContaining('Choose folder', findRichText: true),
      findsOneWidget,
    );
    await closeView(tester, d);
  });

  testWidgets('a chosen key with J, K or / runs its command in the list, '
      'not the list’s key', (tester) async {
    final (_, d) = await openView(tester, window: true);
    // The list has the focus, as after a click on it.
    final list = tester.widget<Focus>(
      find.byWidgetPredicate(
        (w) => w is Focus && w.focusNode?.debugLabel == 'jira list',
      ),
    );
    list.focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    shortcutKeys.value = {'palette': 'Ctrl+Alt+K'};
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.keyK, ctrl: true, alt: true);
    expect(find.byType(Palette), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Palette), findsNothing);
    shortcutKeys.value = {'palette': 'Cmd+/'};
    await tester.pumpAndSettle();
    list.focusNode!.requestFocus();
    await tester.pump();
    await press(tester, LogicalKeyboardKey.slash, cmd: true);
    expect(find.byType(Palette), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget); // the palette's, no JQL
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    // An arrow too: the list's ↓ is the bare key.
    shortcutKeys.value = {'palette': 'Alt+Shift+Cmd+Down'};
    await tester.pumpAndSettle();
    list.focusNode!.requestFocus();
    await tester.pump();
    await press(
      tester,
      LogicalKeyboardKey.arrowDown,
      cmd: true,
      shift: true,
      alt: true,
    );
    expect(find.byType(Palette), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('↓ keeps the selection in view; ⌘⏎ starts work on it, not '
      'on the row before', (tester) async {
    // 40 issues, in two cards: far more than the window shows.
    final many = [
      for (var i = 1; i <= 40; i++)
        issue(
          'ACME-$i',
          'Issue $i',
          i <= 20 ? 'To Do' : 'In Progress',
          i <= 20 ? 'new' : 'indeterminate',
        ),
    ];
    final (fake, d) = await openView(
      tester,
      chats: [chat('c1', 'claude', 'Elsewhere')],
      more: (input) => switch (input) {
        ListJiraIssuesRequest(list: 'mine') => ListJiraIssuesResponse(
          issues: many,
        ),
        _ => null,
      },
    );
    final view = tester.getRect(find.byType(JiraView));
    for (var i = 0; i < 39; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    // The last, In Progress's 20th, on screen.
    final last = find.text('ACME-40');
    expect(last, findsOneWidget);
    expect(tester.getRect(last).bottom, lessThanOrEqualTo(view.bottom));
    expect(tester.getRect(last).top, greaterThanOrEqualTo(view.top));
    // Scrolled back to the top: the selected row isn't built.
    await tester.drag(
      find.text('ACME-30'),
      const Offset(0, 3000),
      kind: PointerDeviceKind.trackpad,
    );
    await tester.pumpAndSettle();
    expect(
      find.text('ACME-40', skipOffstage: false).evaluate().isEmpty ||
          tester.getRect(find.text('ACME-40', skipOffstage: false)).top >
              view.bottom,
      isTrue,
      reason: 'out of view',
    );
    await press(tester, LogicalKeyboardKey.enter, cmd: true);
    await tester.tap(find.textContaining('nushi', findRichText: true).last);
    await tester.pumpAndSettle();
    expect(find.text('Chat on ACME-40 in nushi'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(fake.started, isEmpty);
    await closeView(tester, d);
  });

  testWidgets('back from an issue, the list is where it was scrolled, the '
      'picked row in view', (tester) async {
    final many = [
      for (var i = 1; i <= 40; i++)
        issue('ACME-$i', 'Issue $i', 'To Do', 'new'),
    ];
    final (_, d) = await openView(
      tester,
      more: (input) => switch (input) {
        ListJiraIssuesRequest(list: 'mine') => ListJiraIssuesResponse(
          issues: many,
        ),
        _ => null,
      },
    );
    final view = tester.getRect(find.byType(JiraView));
    await tester.drag(
      find.text('ACME-5'),
      const Offset(0, -600),
      kind: PointerDeviceKind.trackpad,
    );
    await tester.pumpAndSettle();
    final row = find.text('ACME-20');
    final at = tester.getRect(row);
    expect(at.top, greaterThan(view.top + 100));
    expect(at.bottom, lessThan(view.bottom - 100));
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(JiraIssuePane), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.getRect(row), at); // not back at the top

    // Scrolled away from it, ⏎ opens it: back brings it into view.
    await tester.drag(
      row,
      const Offset(0, 3000),
      kind: PointerDeviceKind.trackpad,
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(row).top, greaterThan(view.bottom));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.getRect(row).bottom, lessThanOrEqualTo(view.bottom));
    await closeView(tester, d);
  });

  testWidgets('a row: its chats, its status, Start work', (tester) async {
    final (fake, d) = await openView(
      tester,
      chats: [
        chat('c1', 'claude', 'Passkeys', age: 5)
          ..jiraSite = testSite.id
          ..jiraKey = 'ACME-12',
        chat('c2', 'codex', 'Passkeys again', age: 1)
          ..jiraSite = testSite.id
          ..jiraKey = 'ACME-12',
      ],
      more: (input) => switch (input) {
        ListJiraTransitionsRequest() => ListJiraTransitionsResponse(
          transitions: [JiraTransition(id: '31', name: 'Done', to: 'Done')],
        ),
        _ => null,
      },
    );
    // Its chats: a click opens the newest.
    await tester.tap(find.byTooltip('Open its newest chat (it has 2)'));
    await tester.pumpAndSettle();
    expect(d.selectedId, 'c2');
    expect(d.place, const ChatPlace());
    d.go(const JiraPlace());
    await tester.pumpAndSettle();
    // Its status, from the row.
    await tester.tap(find.text('In Progress'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(MenuItemButton),
        matching: find.text('Done'),
      ),
    );
    await tester.pumpAndSettle();
    final moved = fake.calls.whereType<TransitionJiraIssueRequest>().single;
    expect((moved.key, moved.transition), ('ACME-12', '31'));
    // Start work (the selected row's): a folder, then the New chat
    // dialog with the issue the row holds, its branch named from it (no
    // search of Jira for it).
    await tester.tap(find.byTooltip('Start work\u2002⌘⏎'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('nushi', findRichText: true).last);
    await tester.pumpAndSettle();
    expect(find.text('Chat on ACME-9 in nushi'), findsOneWidget);
    expect(
      find.text('ACME-9-the-sidebar-flickers-when-a-chat-starts'),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final s = fake.started.single;
    expect(
      (s.jiraKey, s.worktree, s.branch),
      ('ACME-9', true, 'ACME-9-the-sidebar-flickers-when-a-chat-starts'),
    );
    expect(fake.calls.whereType<FindJiraIssuesRequest>(), isEmpty);
    await closeView(tester, d);
  });

  testWidgets('sites not listed while the daemon was gone are listed once '
      'it is back', (tester) async {
    var gone = true; // the first ask meets a restarting daemon
    final (fake, d) = await openView(
      tester,
      more: (input) => input is ListJiraSitesRequest && gone
          ? throw ConnectException(
              Code.unavailable,
              'daemon unavailable: connection lost',
            )
          : null,
    );
    expect(find.text('ACME-12'), findsNothing);
    gone = false;
    await fake.restart(tester);
    expect(find.text('daemon unavailable: connection lost'), findsNothing);
    expect(find.text('ACME-12'), findsOneWidget);
    await closeView(tester, d);
  });

  testWidgets('hovering a row moves nothing', (tester) async {
    final (_, d) = await openView(tester);
    final second = find.text('ACME-12');
    final last = find.text('ACME-3');
    final y = (tester.getTopLeft(second).dy, tester.getTopLeft(last).dy);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(second));
    await tester.pump();
    expect(find.byTooltip('Start work'), findsWidgets);
    expect((tester.getTopLeft(second).dy, tester.getTopLeft(last).dy), y);
    await mouse.removePointer();
    await closeView(tester, d);
  });

  testWidgets('every site’s issues, each row naming its site', (tester) async {
    final other = JiraSite(id: 'other.atlassian.net', url: 'https://other');
    final (fake, d) = await openView(tester, sites: [testSite, other]);
    await tester.tap(find.text(testSite.id));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All sites'));
    await tester.pumpAndSettle();
    final asked = fake.calls.whereType<ListJiraIssuesRequest>().toList();
    expect(asked.reversed.take(2).map((r) => r.site).toSet(), {
      testSite.id,
      other.id,
    });
    expect(find.text('Sprint'), findsNothing); // one site's lists
    expect(find.textContaining(other.id, findRichText: true), findsWidgets);
    await closeView(tester, d);
  });

  testWidgets('every site’s issues: a key on two sites is two rows, picked '
      'and opened apart', (tester) async {
    final other = JiraSite(id: 'other.atlassian.net', url: 'https://other');
    final (fake, d) = await openView(tester, sites: [testSite, other]);
    await tester.tap(find.text(testSite.id));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All sites'));
    await tester.pumpAndSettle();
    // Both sites answer the same keys: one row selected, not both.
    List<Task> picked() => [
      for (final r in tester.widgetList<TaskRow>(find.byType(TaskRow)))
        if (r.selected) r.task,
    ];
    expect(picked(), hasLength(1));
    final first = picked().single;
    // ↓ moves to the same key on the other site, and ⏎ opens that one.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final second = picked().single;
    expect(second.issue.key, first.issue.key);
    expect(second.site, isNot(first.site));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<GetJiraIssueRequest>().last.site, second.site);
    await closeView(tester, d);
  });

  testWidgets('JQL’s suggestions: the picked row’s fill is set in from the '
      'box and rounded, as a menu’s', (tester) async {
    final (_, d) = await openView(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'project ');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    Finder around(bool Function(BoxDecoration) is_) => find.ancestor(
      of: find.text('=').first,
      matching: find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            is_(w.decoration! as BoxDecoration),
      ),
    );
    final card = BorderRadius.circular(NushiTheme.card);
    final picked = around((b) => b.color != null).first;
    final row = tester.getRect(picked);
    final suggestions = around((b) => b.borderRadius == card).first;
    final box = tester.getRect(suggestions);
    // A card with no outline (ADR 0111), then its padding: no fill
    // reaches a corner.
    expect(
      (tester.widget<Container>(suggestions).decoration! as BoxDecoration)
          .border,
      isNull,
    );
    expect(row.left, box.left + 5);
    expect(row.right, box.right - 5);
    expect(row.top, box.top + 2 + 5); // under the box's own margin
    expect(
      (tester.widget<Container>(picked).decoration! as BoxDecoration)
          .borderRadius,
      BorderRadius.circular(NushiTheme.inner(NushiTheme.card, 5)),
    );
    await render(tester, find.byType(JiraView), 'jira_jql_suggestions');
    await closeView(tester, d);
  });

  testWidgets('the sprint, a saved search, JQL', (tester) async {
    final (fake, d) = await openView(tester);
    await tester.tap(find.text('Sprint'));
    await tester.pumpAndSettle();
    expect(find.text('ACME board, Sprint 4'), findsOneWidget);
    await tester.tap(find.text('Bugs'));
    await tester.pumpAndSettle();
    expect(
      fake.calls.whereType<ListJiraIssuesRequest>().last.jql,
      'type = Bug',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'project = ACME');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      fake.calls.whereType<ListJiraIssuesRequest>().last.jql,
      'project = ACME',
    );
    expect(find.text('Found by JQL'), findsOneWidget);
    await tester.tap(find.text('Save…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'ACME');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final saved = fake.calls.whereType<SetJiraSearchesRequest>().single;
    expect(saved.searches.map((s) => '${s.name}: ${s.jql}'), [
      'Bugs: type = Bug',
      'ACME: project = ACME',
    ]);
    await closeView(tester, d);
  });

  testWidgets('removing a saved search leaves the one shown showing, not '
      'the next', (tester) async {
    var searches = [
      JiraSearch(name: 'Bugs', jql: 'type = Bug'),
      JiraSearch(name: 'Later', jql: 'labels = later'),
      JiraSearch(name: 'Old', jql: 'created < -1y'),
    ];
    final (fake, d) = await openView(
      tester,
      more: (input) {
        if (input is SetJiraSearchesRequest) searches = [...input.searches];
        return switch (input) {
          ListJiraSitesRequest() => ListJiraSitesResponse(
            sites: [
              testSite.deepCopy()
                ..searches.clear()
                ..searches.addAll(searches),
            ],
          ),
          SetJiraSearchesRequest() => SetJiraSearchesResponse(),
          _ => null,
        };
      },
    );
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bugs'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove the search'));
    await tester.pumpAndSettle();
    expect(searches.map((s) => s.name), ['Later', 'Old']);
    expect(
      fake.calls.whereType<ListJiraIssuesRequest>().last.jql,
      'labels = later',
    );
    // Removing the one shown goes back to Mine.
    await tester.tap(find.text('Later'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove the search'));
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<ListJiraIssuesRequest>().last.list, 'mine');
    await closeView(tester, d);
  });

  testWidgets('an issue shown from elsewhere, or a subtask, stays open as '
      'the list is asked again', (tester) async {
    final (_, d) = await openView(tester);
    await tester.pumpWidget(const SizedBox());
    // Not in Mine: a chat's issue, say, assigned to someone else.
    showIssue(d, testSite.id, 'ACME-77');
    await tester.pumpWidget(themed(JiraView(d)));
    await tester.pumpAndSettle();
    expect(shown(tester), 'ACME-77');
    await tester.pump(jiraPoll);
    await tester.pumpAndSettle();
    expect(shown(tester), 'ACME-77');
    // A subtask, opened from its parent, through the poll.
    tester.widget<JiraIssuePane>(find.byType(JiraIssuePane)).onOpen('ACME-78');
    await tester.pumpAndSettle();
    await tester.pump(jiraPoll);
    await tester.pumpAndSettle();
    expect(shown(tester), 'ACME-78');
    expect(
      tester.widget<JiraIssuePane>(find.byType(JiraIssuePane)).site,
      testSite.id,
    );
    // Back: the list.
    await tester.tap(find.byTooltip('The list\u2002Esc'));
    await tester.pumpAndSettle();
    expect(find.byType(JiraIssuePane), findsNothing);
    await closeView(tester, d);
  });

  testWidgets('a list that fails says why', (tester) async {
    final (_, d) = await openView(
      tester,
      more: (input) => input is ListJiraIssuesRequest
          ? throw Exception('Jira asks to wait 30s before more requests')
          : null,
    );
    expect(find.textContaining('Jira asks to wait'), findsOneWidget);
    await closeView(tester, d);
  });

  testWidgets('every site’s issues with one site failing: the others show, '
      'and the line names the one that failed', (tester) async {
    final other = JiraSite(id: 'other.atlassian.net', url: 'https://other');
    var otherFails = true;
    var more = false;
    final (_, d) = await openView(
      tester,
      sites: [testSite, other],
      more: (input) => switch (input) {
        ListJiraIssuesRequest(site: 'other.atlassian.net') when otherFails =>
          throw ConnectException(Code.unauthenticated, 'the token has expired'),
        ListJiraIssuesRequest(site: 'other.atlassian.net') =>
          ListJiraIssuesResponse(
            issues: [issue('OTH-1', 'On the other site', 'To Do', 'new')],
          ),
        ListJiraIssuesRequest(list: 'mine') when more => ListJiraIssuesResponse(
          issues: [issue('ACME-77', 'Come in since', 'To Do', 'new')],
        ),
        _ => null,
      },
    );
    await tester.tap(find.text(testSite.id));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All sites'));
    await tester.pumpAndSettle();
    expect(find.text('ACME-12'), findsWidgets);
    expect(
      find.text('other.atlassian.net: the token has expired'),
      findsOneWidget,
    );
    // Both answer, then the other fails on the poll: its rows stay, as
    // they were, and the first site's move on.
    otherFails = false;
    await tester.pump(jiraPoll);
    await tester.pumpAndSettle();
    expect(find.text('OTH-1'), findsOneWidget);
    expect(find.textContaining('token has expired'), findsNothing);
    expect(find.textContaining("Couldn't refresh"), findsNothing);
    (otherFails, more) = (true, true);
    await tester.pump(jiraPoll);
    await tester.pumpAndSettle();
    expect(find.text('OTH-1'), findsOneWidget);
    expect(find.text('ACME-77'), findsOneWidget);
    expect(find.text('ACME-12'), findsNothing);
    // The other site's rows are from before: the bar says the list is
    // partly not refreshed, as one site's own would.
    expect(find.textContaining("Couldn't refresh"), findsOneWidget);
    otherFails = false;
    await tester.pump(jiraPoll);
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't refresh"), findsNothing);
    await closeView(tester, d);
  });

  testWidgets('every site’s issues: a quiet poll keeps the error line true '
      'to the sites failing now', (tester) async {
    final other = JiraSite(id: 'other.atlassian.net', url: 'https://other');
    final third = JiraSite(id: 'third.atlassian.net', url: 'https://third');
    var otherFails = true;
    var thirdFails = false;
    final (_, d) = await openView(
      tester,
      sites: [testSite, other, third],
      more: (input) => switch (input) {
        ListJiraIssuesRequest(site: 'other.atlassian.net') when otherFails =>
          throw ConnectException(Code.unauthenticated, 'the token has expired'),
        ListJiraIssuesRequest(site: 'third.atlassian.net') when thirdFails =>
          throw ConnectException(Code.unavailable, 'third is down'),
        ListJiraIssuesRequest(site: 'other.atlassian.net') ||
        ListJiraIssuesRequest(
          site: 'third.atlassian.net',
        ) => ListJiraIssuesResponse(),
        _ => null,
      },
    );
    await tester.tap(find.text(testSite.id));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All sites'));
    await tester.pumpAndSettle();
    expect(
      find.text('other.atlassian.net: the token has expired'),
      findsOneWidget,
    );
    // The other site answers now, and the third fails: the line no longer
    // blames the other.
    (otherFails, thirdFails) = (false, true);
    await tester.pump(jiraPoll);
    await tester.pumpAndSettle();
    expect(find.textContaining('token has expired'), findsNothing);
    expect(find.text('third.atlassian.net: third is down'), findsOneWidget);
    await closeView(tester, d);
  });

  testWidgets('the sprint list asks for its board first', (tester) async {
    final (fake, d) = await openView(
      tester,
      sites: [testSite.deepCopy()..board = Int64.ZERO],
    );
    await tester.tap(find.text('Sprint'));
    await tester.pumpAndSettle();
    expect(find.text('Pick the board…'), findsOneWidget);
    expect(
      fake.calls.whereType<ListJiraIssuesRequest>().where(
        (r) => r.list == 'sprint',
      ),
      isEmpty,
    );
    await closeView(tester, d);
  });

  testWidgets('a token the keychain wants an OK for', (tester) async {
    final (fake, d) = await openView(
      tester,
      sites: [testSite.deepCopy()..needsOk = true],
    );
    await tester.tap(find.text('Allow…'));
    await tester.pumpAndSettle();
    expect(
      fake.calls.whereType<AllowJiraTokenRequest>().single.site,
      testSite.id,
    );
    await closeView(tester, d);
  });

  testWidgets('a site added in Settings, over the view, shows once '
      'Settings closes', (tester) async {
    var sites = <JiraSite>[];
    final (_, d) = await openView(
      tester,
      more: (input) => input is ListJiraSitesRequest
          ? ListJiraSitesResponse(sites: sites)
          : null,
    );
    expect(
      find.textContaining('Settings › Jira', findRichText: true),
      findsOneWidget,
    );
    d.openSettings(section: SettingsSection.jira);
    await tester.pumpAndSettle();
    sites = [testSite];
    d.closeSettings();
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Settings › Jira', findRichText: true),
      findsNothing,
    );
    expect(find.text('Log in with a passkey'), findsOneWidget);
    await closeView(tester, d);
  });

  testWidgets('an older list answer never shows under the list picked '
      'since, which has nothing to ask', (tester) async {
    final hold = Completer<void>();
    var mine = 0;
    final (_, d) = await openView(
      tester,
      more: (input) =>
          input is ListJiraIssuesRequest &&
              input.list == 'mine' &&
              !input.cached &&
              ++mine == 2
          ? hold.future.then(
              (_) => ListJiraIssuesResponse(
                issues: [issue('ACME-77', 'From Mine', 'To Do', 'new')],
              ),
            )
          : null,
    );
    // ⌘R on Mine, held; then JQL, with nothing typed.
    await tester.tap(find.byTooltip('Refresh\u2002⌘R'));
    await tester.pump();
    await tester.tap(find.text('JQL'));
    await tester.pump();
    hold.complete();
    await tester.pumpAndSettle();
    expect(find.text('From Mine'), findsNothing);
    expect(find.text('Type JQL, then Enter'), findsOneWidget);
    await closeView(tester, d);
  });

  testWidgets('a search named after the view went is saved, without the '
      'view', (tester) async {
    final (fake, d) = await openView(
      tester,
      more: (input) =>
          input is SetJiraSearchesRequest ? SetJiraSearchesResponse() : null,
    );
    await tester.tap(find.text('JQL'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'project = ACME');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save…'));
    await tester.pumpAndSettle();
    // The view goes under the dialog (a chat picked from the menu bar).
    await tester.pumpWidget(themed(const Text('A chat'), banner: false));
    await tester.pump();
    expect(find.byType(JiraView), findsNothing);
    await tester.enterText(find.byType(TextField).last, 'ACME');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      fake.calls.whereType<SetJiraSearchesRequest>().single.searches.last.name,
      'ACME',
    );
    await closeView(tester, d);
  });

  testWidgets('no site yet', (tester) async {
    final (_, d) = await openView(tester, sites: []);
    expect(
      find.textContaining('Settings › Jira', findRichText: true),
      findsOneWidget,
    );
    await closeView(tester, d);
  });

  testWidgets('sites that could not be listed say why, with Try again, '
      'not that there are none', (tester) async {
    var refuse = true;
    final (_, d) = await openView(
      tester,
      more: (input) => input is ListJiraSitesRequest && refuse
          ? throw StateError('the keychain is locked')
          : null,
    );
    expect(find.text('Bad state: the keychain is locked'), findsOneWidget);
    expect(
      find.textContaining('Settings › Jira', findRichText: true),
      findsNothing,
    );
    refuse = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Bad state: the keychain is locked'), findsNothing);
    expect(find.text('Log in with a passkey'), findsOneWidget);
    await closeView(tester, d);
  });

  for (final (name, tokens) in [
    ('dark', Tokens.dark),
    ('light', Tokens.light),
  ]) {
    for (final (width, size) in [
      ('narrow', const Size(760, 560)),
      ('wide', const Size(1300, 560)),
    ]) {
      testWidgets('golden, $width, $name', (tester) async {
        final (_, d) = await openView(
          tester,
          tokens: tokens,
          size: size,
          chats: [
            for (final (id, agent) in [('c1', 'claude'), ('c2', 'codex')])
              chat(id, agent, 'Passkeys')
                ..jiraSite = testSite.id
                ..jiraKey = 'ACME-12',
          ],
        );
        await expectLater(
          find.byType(JiraView),
          matchesGoldenFile('goldens/jira_view_${width}_$name.png'),
        );
        await tester.tap(find.text('Log in with a passkey'));
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(JiraView),
          matchesGoldenFile('goldens/jira_details_${width}_$name.png'),
        );
        await closeView(tester, d);
      });
    }

    // Jira's window golden.
    testWidgets('the window, 1700 wide, $name', (tester) async {
      final (_, d) = await openView(
        tester,
        tokens: tokens,
        size: const Size(1700, 900),
        window: true,
      );
      expect(find.text('Log in with a passkey'), findsOne);
      expectTextInside(tester, 1700);
      await expectLater(
        find.byType(NushiApp),
        matchesGoldenFile('goldens/jira_window_1700_$name.png'),
      );
      await closeView(tester, d);
    }, variant: onMac);

    // The window at both widths, the list and then an issue's page, to
    // look at (`make renders`).
    for (final w in [1700.0, 720.0]) {
      if (!lightCopy(tokens.brightness)) {
        testWidgets('the list and an issue, ${w.round()} wide, $name', (
          tester,
        ) async {
          final (_, d) = await openView(
            tester,
            tokens: tokens,
            size: Size(w, 900),
            window: true,
          );
          final app = find.byType(NushiApp);
          expectTextInside(tester, w);
          await render(tester, app, 'jira_list_${w.round()}_$name');
          await tester.tap(find.text('Log in with a passkey'));
          await tester.pumpAndSettle();
          expectTextInside(tester, w);
          await render(tester, app, 'jira_issue_${w.round()}_$name');
          await closeView(tester, d);
        }, variant: onMac);
      }
      // Every site's list with one site failing, to look at its line.
      renderTest('every site, one failing, ${w.round()} wide, $name', (
        tester,
      ) async {
        final other = JiraSite(id: 'other.atlassian.net', url: 'https://o');
        final (_, d) = await openView(
          tester,
          tokens: tokens,
          size: Size(w, 900),
          window: true,
          sites: [testSite, other],
          more: (input) =>
              input is ListJiraIssuesRequest && input.site == other.id
              ? throw ConnectException(
                  Code.unauthenticated,
                  'Jira refused the token: it has expired',
                )
              : null,
        );
        await tester.tap(find.text(testSite.id));
        await tester.pumpAndSettle();
        await tester.tap(find.text('All sites'));
        await tester.pumpAndSettle();
        expectTextInside(tester, w);
        await render(
          tester,
          find.byType(NushiApp),
          'jira_one_site_failing_${w.round()}_$name',
        );
        await closeView(tester, d);
      }, variant: onMac);
    }
  }
}
