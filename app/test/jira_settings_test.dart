import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/jira/jira_settings.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/native/native.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'settings_harness.dart';

List<JiraSite> _sites() => [
  JiraSite(
    id: 'acme.atlassian.net',
    url: 'https://acme.atlassian.net',
    email: 'me@acme.com',
    name: 'Test User',
    // "in 5 days": the dialog reads the clock.
    expires: Int64(
      fixtureNow
          .add(const Duration(days: 5) - const Duration(hours: 1))
          .millisecondsSinceEpoch,
    ),
  ),
  JiraSite(
    id: 'side.atlassian.net',
    url: 'https://side.atlassian.net',
    email: 'me@side.dev',
    scoped: true,
    needsOk: true,
    problem:
        'the keychain needs your OK for this build of Nushi to read the '
        'token: Settings › Jira',
  ),
];

Future<(FakeDaemon, Daemon)> _open(
  WidgetTester tester, {
  List<JiraSite>? sites,
  Tokens tokens = Tokens.dark,
  String tokenKept = '',
  Size size = const Size(1000, 760),
}) async {
  final fake = FakeDaemon([]);
  var list = sites ?? _sites();
  fake.answer = (input) => switch (input) {
    ListJiraSitesRequest() => ListJiraSitesResponse(sites: list),
    CheckJiraSiteRequest() => CheckJiraSiteResponse(name: 'Test User'),
    AddJiraSiteRequest(:final token) when token != 'good' =>
      throw ConnectException(
        Code.failedPrecondition,
        'Jira refused the email and API token: wrong, revoked or expired',
      ),
    AddJiraSiteRequest() => () {
      final s = JiraSite(id: 'new.atlassian.net', name: 'Test User');
      list = [...list, s];
      return AddJiraSiteResponse(site: s);
    }(),
    RemoveJiraSiteRequest(:final site) => () {
      list = [...list.where((s) => s.id != site)];
      return RemoveJiraSiteResponse(tokenKept: tokenKept);
    }(),
    _ => null,
  };
  final d = await fake.connect(tester);
  await pumpSettings(
    tester,
    d,
    SettingsSection.jira,
    tokens: tokens,
    size: size,
  );
  return (fake, d);
}

void main() {
  setUpAll(loadFonts);

  test('a token close to its end is warned about', () {
    JiraSite inDays(int d) => JiraSite(
      expires: Int64(fixtureNow.add(Duration(days: d)).millisecondsSinceEpoch),
    );
    expect(expiryWarning(JiraSite(), fixtureNow), isNull);
    expect(expiryWarning(inDays(30), fixtureNow), isNull);
    expect(expiryWarning(inDays(5), fixtureNow), 'The token expires in 5 days');
    expect(expiryWarning(inDays(1), fixtureNow), 'The token expires in 1 day');
    expect(expiryWarning(inDays(-1), fixtureNow), 'The token has expired');
  });

  testWidgets('each site with who its token is, or what is wrong', (
    tester,
  ) async {
    final (fake, d) = await _open(tester);
    expect(find.text('acme.atlassian.net'), findsOneWidget);
    // Who the token is beside its email, and its state in a pill.
    expect(find.text('Test User, me@acme.com'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('account-state-acme.atlassian.net')),
        matching: find.text('Connected'),
      ),
      findsOne,
    );
    expect(find.textContaining('The token expires in'), findsOneWidget);
    expect(find.text('me@side.dev, scoped token'), findsOneWidget);
    expect(find.textContaining('needs your OK to read'), findsOneWidget);
    // Only the site that works is checked with Jira.
    expect(fake.calls.whereType<CheckJiraSiteRequest>().map((r) => r.site), [
      'acme.atlassian.net',
    ]);
    await tester.tap(find.text('Allow…'));
    await tester.pumpAndSettle();
    expect(
      fake.calls.whereType<AllowJiraTokenRequest>().single.site,
      'side.atlassian.net',
    );
    await tester.tap(
      find.byKey(const ValueKey('account-more-acme.atlassian.net')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove site…'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Remove').last);
    await tester.pumpAndSettle();
    expect(
      fake.calls.whereType<RemoveJiraSiteRequest>().single.site,
      'acme.atlassian.net',
    );
    d.dispose();
  });

  Future<void> removeAcme(WidgetTester tester) async {
    await tester.tap(
      find.byKey(const ValueKey('account-more-acme.atlassian.net')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove site…'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Remove').last);
    await tester.pumpAndSettle();
  }

  for (final width in [1700.0, 720.0]) {
    testWidgets('a token the keychain kept is said, plainly, with its '
        'item, ${width.toInt()} wide', (tester) async {
      final (_, d) = await _open(
        tester,
        tokenKept: 'Nushi: Jira API token for acme.atlassian.net',
        size: Size(width, 760),
      );
      await removeAcme(tester);
      expect(find.text('acme.atlassian.net'), findsNothing);
      final note = find.text(
        'Removed. Its token is still in your keychain as '
        '“Nushi: Jira API token for acme.atlassian.net”: delete it there.',
      );
      expect(note, findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('token-kept')),
          matching: find.byIcon(Icons.warning_amber_rounded),
        ),
        findsOneWidget,
      );
      expectTextInside(tester, width);
      await render(
        tester,
        find.byType(MaterialApp),
        'jira_settings_token_kept_${width.toInt()}',
      );
      await tester.pump(const Duration(seconds: 10));
      expect(note, findsOneWidget);
      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();
      d.dispose();
    });
  }

  testWidgets('on Linux the note says keyring', (tester) async {
    native.conventions = linuxConventions;
    final (_, d) = await _open(
      tester,
      tokenKept: 'Nushi: Jira API token for acme.atlassian.net',
    );
    await removeAcme(tester);
    expect(
      find.textContaining('still in your keyring as', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();
    d.dispose();
  });

  testWidgets('a token the keychain deleted, or an older daemon, says '
      'nothing more', (tester) async {
    final (_, d) = await _open(tester);
    await removeAcme(tester);
    expect(find.text('acme.atlassian.net'), findsNothing);
    expect(find.byKey(const ValueKey('token-kept')), findsNothing);
    d.dispose();
  });

  testWidgets('a list that fails says why, not a blank page', (tester) async {
    var fail = true;
    final fake = FakeDaemon([])
      ..answer = (input) => switch (input) {
        ListJiraSitesRequest() when fail => throw ConnectException(
          Code.unavailable,
          'daemon unavailable',
        ),
        ListJiraSitesRequest() => ListJiraSitesResponse(sites: _sites()),
        CheckJiraSiteRequest() => CheckJiraSiteResponse(name: 'Test User'),
        _ => null,
      };
    final d = await fake.connect(tester);
    await pumpSettings(tester, d, SettingsSection.jira);
    expect(find.text('daemon unavailable'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('acme.atlassian.net'), findsOneWidget);
    expect(find.text('daemon unavailable'), findsNothing);
    d.dispose();
  });

  testWidgets('a list that failed while the daemon was gone is asked for '
      'again once it is back', (tester) async {
    var fail = true;
    final fake = FakeDaemon([])
      ..answer = (input) => switch (input) {
        ListJiraSitesRequest() when fail => throw ConnectException(
          Code.unavailable,
          'daemon unavailable: connection lost',
        ),
        ListJiraSitesRequest() => ListJiraSitesResponse(sites: _sites()),
        CheckJiraSiteRequest() => CheckJiraSiteResponse(name: 'Test User'),
        _ => null,
      };
    final d = await fake.connect(tester);
    await pumpSettings(tester, d, SettingsSection.jira);
    expect(find.text('daemon unavailable: connection lost'), findsOneWidget);
    fail = false;
    await fake.restart(tester);
    expect(find.text('acme.atlassian.net'), findsOneWidget);
    expect(find.text('daemon unavailable: connection lost'), findsNothing);
    d.dispose();
  });

  testWidgets('adding a site checks its token', (tester) async {
    final (fake, d) = await _open(tester, sites: []);
    // No site yet: the form is open.
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'new.atlassian.net');
    await tester.enterText(fields.at(1), 'me@new.dev');
    await tester.enterText(fields.at(2), 'bad');
    await tester.enterText(fields.at(3), '2027-01-02');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Jira refused'), findsOneWidget);
    await tester.enterText(fields.at(2), 'good');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    final add = fake.calls.whereType<AddJiraSiteRequest>().last;
    expect(add.url, 'https://new.atlassian.net');
    expect(add.email, 'me@new.dev');
    expect(
      DateTime.fromMillisecondsSinceEpoch(add.expires.toInt()),
      DateTime(2027, 1, 2),
    );
    expect(find.text('new.atlassian.net'), findsOneWidget);
    expect(find.textContaining('Test User, '), findsOneWidget);
    expect(find.text('Add a site'), findsOneWidget);
    d.dispose();
  });
}
