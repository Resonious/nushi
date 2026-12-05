import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/browser/browser_pane.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/controls.dart' show Toggle;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/markdown/markdown.dart';
import 'package:nushi/preview/preview_entry.dart';
import 'package:nushi/settings/settings.dart';

import 'browser_fixture.dart';
import 'fake_daemon.dart';
import 'harness.dart';
import 'settings_harness.dart';

// A chat's links to this Mac or the local network open in a browser tab
// beside it, with Open local links in built-in browser on (ADR 0094); other
// sites, and every link with it off, in the default browser.
void main() {
  setUpAll(loadFonts);

  test('where a link opens: the setting, the room, the address', () {
    final local = Uri.parse('http://localhost:5173/');
    for (final (url, setting, fits, tab) in [
      (local, true, true, true),
      (Uri.parse('http://127.0.0.1:8080/'), true, true, true),
      (Uri.parse('http://192.168.1.20/'), true, true, true),
      (Uri.parse('http://printer.local/'), true, true, true),
      (Uri.parse('http://[::1]:3000/'), true, true, true),
      // A site on the internet: the browser.
      (Uri.parse('https://example.com/docs'), true, true, false),
      (Uri.parse('https://github.com/o/r/pull/1'), true, true, false),
      (local, false, true, false), // the setting off
      (local, true, false, false), // no room for the pane
      (local, false, false, false),
      // A user name: the tab loads none, so the browser has it.
      (Uri.parse('http://a@localhost:5173/'), true, true, false),
    ]) {
      expect(
        linkInTab(url, setting: setting, fits: fits),
        tab,
        reason: '$url $setting $fits',
      );
    }
  });

  /// Links opened in the default browser while the test runs.
  List<Uri> outside() {
    final opened = <Uri>[];
    final was = openWebOutside;
    openWebOutside = (url) async => opened.add(url);
    addTearDown(() => openWebOutside = was);
    return opened;
  }

  /// The app at [width] on a chat whose agent replied with a link, and
  /// ran a tool whose output has one; with [listing], its folder's
  /// listing for the Files pane stays open, as a daemon's does.
  Future<Daemon> app(
    WidgetTester tester, {
    double width = 1700,
    bool listing = false,
  }) async {
    showDetails.value = false;
    final c = chat('c', 'claude', 'Build the tea shop');
    final fake = FakeDaemon([c])
      ..chatItems['c'] = [
        Item(
          id: 't',
          kind: ItemKind.ITEM_KIND_TOOL_CALL,
          title: 'Fetch the tea list',
          status: 'completed',
          text: 'Found [the list](https://tea.example/list).',
        ),
        Item(
          id: 'm',
          kind: ItemKind.ITEM_KIND_AGENT_MESSAGE,
          text: 'It runs at [the dev server](http://localhost:5173/).',
        ),
      ];
    if (listing) {
      final files = StreamController<WatchChatFolderResponse>();
      // Not waited on: a stream no one listened to (the Files pane never
      // opened) is never done, so its close's future never completes.
      addTearDown(() => unawaited(files.close()));
      fake.streams = (i) => i is WatchChatFolderRequest ? files.stream : null;
    }
    final d = await openApp(tester, fake, size: Size(width, 900));
    return d;
  }

  Future<void> tapLink(WidgetTester tester, String text) async {
    await tester.tap(find.textContaining(text, findRichText: true).last);
    await tester.pumpAndSettle();
  }

  testWidgets('a message’s link opens in a browser tab beside the chat', (
    tester,
  ) async {
    final fakes = browserFakes();
    final browser = outside();
    final d = await app(tester);
    await tapLink(tester, 'the dev server');
    final tab = d.chats['c']!.browser.shown.value;
    expect(tab, isA<BrowserTab>());
    expect(tab!.address.value, 'http://localhost:5173/');
    expect(find.byType(BrowserPane), findsOneWidget);
    expect(fakes.hosts.single.opened, [Uri.parse('http://localhost:5173/')]);
    expect(browser, isEmpty);
    expect(fakes.opened, isEmpty);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a site’s link, here in a tool call’s output, opens in the '
      'default browser', (tester) async {
    browserFakes();
    final browser = outside();
    final d = await app(tester);
    await tapLink(tester, 'the dev server');
    await tester.tap(find.text('Fetch the tea list'));
    await tester.pumpAndSettle();
    await tapLink(tester, 'the list');
    final tabs = d.chats['c']!.browser.tabs.value;
    expect([for (final t in tabs) t.address.value], ['http://localhost:5173/']);
    expect(browser, [Uri.parse('https://tea.example/list')]);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('with the setting off, the default browser', (tester) async {
    browserFakes();
    final browser = outside();
    linksInBrowserTab.value = false;
    final d = await app(tester);
    await tapLink(tester, 'the dev server');
    expect(browser, [Uri.parse('http://localhost:5173/')]);
    expect(d.chats['c']!.browser.shown.value, isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('in a window too narrow for the pane, the default browser', (
    tester,
  ) async {
    browserFakes();
    final browser = outside();
    final d = await app(tester, width: 720);
    await tapLink(tester, 'the dev server');
    expect(browser, [Uri.parse('http://localhost:5173/')]);
    expect(d.chats['c']!.browser.shown.value, isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('in a window of 1200, a browser tab beside the chat', (
    tester,
  ) async {
    browserFakes();
    final browser = outside();
    final d = await app(tester, width: 1200, listing: true);
    await tapLink(tester, 'the dev server');
    expect(d.chats['c']!.browser.shown.value, isA<BrowserTab>());
    expect(browser, isEmpty);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('with the Files pane and a side chat opened since, the default '
      'browser', (tester) async {
    browserFakes();
    final browser = outside();
    final d = await app(tester, width: 1200, listing: true);
    final c = d.chats['c']!;
    // Neither lays the chat area out again: the room is worked out as the
    // link is clicked.
    filesChats.value = {'c'};
    c.side.value = ChatState('s', '/Users/me')..title = 'Side';
    await tester.pumpAndSettle();
    await tapLink(tester, 'the dev server');
    expect(browser, [Uri.parse('http://localhost:5173/')]);
    expect(c.browser.shown.value, isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('outside a chat (Jira, GitHub, the phone), the default browser', (
    tester,
  ) async {
    final browser = outside();
    await tester.pumpWidget(
      themed(const AgentMarkdown('See [the issue](https://jira.example/T-1).')),
    );
    await tapLink(tester, 'the issue');
    expect(browser, [Uri.parse('https://jira.example/T-1')]);
  });

  testWidgets('Settings › General has the switch, on at first', (tester) async {
    final fake = FakeDaemon([])..settings = Settings(sleepAfterMinutes: 30);
    final d = await fake.connect(tester);
    await pumpSettings(tester, d, SettingsSection.general);
    expect(find.text('Open local links in built-in browser'), findsOneWidget);
    expect(linksInBrowserTab.value, isTrue);
    final row = find.ancestor(
      of: find.text('Open local links in built-in browser'),
      matching: find.byType(Row),
    );
    await tester.tap(
      find.descendant(of: row.first, matching: find.byType(Toggle)).first,
    );
    await tester.pumpAndSettle();
    expect(linksInBrowserTab.value, isFalse);
    expect(readSaved()['linksInBrowserTab'], isFalse);
    d.dispose();
  });
}
