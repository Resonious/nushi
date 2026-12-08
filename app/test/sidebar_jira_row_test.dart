import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/sidebar/sidebar.dart';

import 'fake_daemon.dart';
import 'harness.dart';

final _site = JiraSite(
  id: 'kestrel.atlassian.net',
  url: 'https://kestrel.atlassian.net',
  email: 'sam@kestrel.dev',
  name: 'Sam Rowe',
);

/// The sidebar's foot row [label], as a finder.
Finder _row(String label) =>
    find.descendant(of: find.byType(Sidebar), matching: find.text(label));

/// The window on a fake whose ListJiraSites answers [sites] (a Future of
/// them, to answer later; a thrown error fails it), the sidebar shown.
Future<(FakeDaemon, Daemon)> _window(
  WidgetTester tester,
  FutureOr<List<JiraSite>> Function() sites,
) async {
  viewport(tester, const Size(1200, 700));
  sidebarHidden.value = false;
  final fake = FakeDaemon([chat('a', 'claude', 'Tidy the release notes')])
    ..answer = (input) => switch (input) {
      ListJiraSitesRequest() => () async {
        return ListJiraSitesResponse(sites: await sites());
      }(),
      CheckJiraSiteRequest() => CheckJiraSiteResponse(name: 'Sam Rowe'),
      ListJiraIssuesRequest() => ListJiraIssuesResponse(),
      _ => null,
    };
  final d = await fake.connect(tester);
  d.select('a');
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return (fake, d);
}

/// Where GitHub's and Settings' rows sit.
List<Rect> _foot(WidgetTester tester) => [
  tester.getRect(_row('GitHub')),
  tester.getRect(_row('Settings')),
];

void main() {
  setUpAll(loadFonts);

  testWidgets('no Jira site: the foot has only GitHub and Settings', (
    tester,
  ) async {
    final (_, d) = await _window(tester, () => []);
    expect(_row('Jira'), findsNothing);
    expect(_row('GitHub'), findsOne);
    expect(_row('Settings'), findsOne);
    await render(tester, find.byType(Sidebar), 'jira_row_none');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a Jira site: the row shows once the daemon said, above '
      'GitHub, which stays put', (tester) async {
    final listed = Completer<List<JiraSite>>();
    final (_, d) = await _window(tester, () => listed.future);
    // Not known yet: no row that might go.
    expect(_row('Jira'), findsNothing);
    final before = _foot(tester);
    listed.complete([_site]);
    await tester.pumpAndSettle();
    expect(_row('Jira'), findsOne);
    expect(_foot(tester), before);
    expect(
      tester.getRect(_row('Jira')).top,
      lessThan(tester.getRect(_row('GitHub')).top),
    );
    await render(tester, find.byType(Sidebar), 'jira_row_site');
    await tester.tap(_row('Jira'));
    await tester.pump();
    expect(d.place, isA<JiraPlace>());
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a site added in Settings brings the row, without a '
      'restart', (tester) async {
    var sites = <JiraSite>[];
    final (fake, d) = await _window(tester, () => sites);
    fake.on(
      (input) => switch (input) {
        AddJiraSiteRequest() => () {
          sites = [_site];
          return AddJiraSiteResponse(site: _site);
        }(),
        _ => null,
      },
    );
    expect(_row('Jira'), findsNothing);
    d.openSettings(section: SettingsSection.jira);
    await tester.pumpAndSettle();
    // No site yet: the form is open.
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'kestrel.atlassian.net');
    await tester.enterText(fields.at(1), 'sam@kestrel.dev');
    await tester.enterText(fields.at(2), 'a-token');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    d.closeSettings();
    await tester.pumpAndSettle();
    expect(_row('Jira'), findsOne);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('the last site removed in Settings takes the row', (
    tester,
  ) async {
    var sites = [_site];
    final (fake, d) = await _window(tester, () => sites);
    fake.on(
      (input) => switch (input) {
        RemoveJiraSiteRequest() => () {
          sites = [];
          return RemoveJiraSiteResponse();
        }(),
        _ => null,
      },
    );
    expect(_row('Jira'), findsOne);
    d.openSettings(section: SettingsSection.jira);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('account-more-kestrel.atlassian.net')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove site…'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Remove').last);
    await tester.pumpAndSettle();
    d.closeSettings();
    await tester.pumpAndSettle();
    expect(_row('Jira'), findsNothing);
    expect(_row('GitHub'), findsOne);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a site added elsewhere shows once the daemon is back', (
    tester,
  ) async {
    var sites = <JiraSite>[];
    final (fake, d) = await _window(tester, () => sites);
    expect(_row('Jira'), findsNothing);
    sites = [_site];
    await fake.restart(tester);
    expect(_row('Jira'), findsOne);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a failed read keeps the last answer', (tester) async {
    var fail = true;
    List<JiraSite> sites() => fail
        ? throw ConnectException(Code.internal, 'reading the sites failed')
        : [_site];
    final (fake, d) = await _window(tester, sites);
    // Never known: no row.
    expect(_row('Jira'), findsNothing);
    fail = false;
    await fake.restart(tester);
    expect(_row('Jira'), findsOne);
    // Known, then a read that fails: the row stays.
    fail = true;
    await fake.restart(tester);
    expect(_row('Jira'), findsOne);
    await closeView(tester, d);
  }, variant: onMac);
}
