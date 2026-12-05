import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat_files.dart' show folderThere;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/window/visits.dart';
import 'package:nushi/window/where_you_were.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// Where the window was comes back after a relaunch (ADR 0027's amendment
// of 2026-12-02): an update quits the app and opens the new one at once.

List<Chat> _chats() => [
  chat('rose', 'claude', 'Prune the roses'),
  chat('fern', 'claude', 'Water the ferns', age: 5),
  chat('kale', 'codex', 'Plant the kale', age: 9),
];

/// The app on [fake], connected and settled, nothing picked by the test.
Future<Daemon> _launch(WidgetTester tester, FakeDaemon fake) async {
  viewport(tester, const Size(1700, 900));
  final d = await fake.connect(tester);
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return d;
}

/// Quits [d] and launches again on [fake], the prefs read from `app.json`
/// as a new launch reads them.
Future<Daemon> _relaunch(WidgetTester tester, Daemon d, FakeDaemon fake) async {
  await closeView(tester, d);
  whereYouWere.readFrom(readSaved());
  return await _launch(tester, fake);
}

List<String> _reopens(FakeDaemon fake) => [
  for (final c in fake.calls)
    if (c is ReopenChatRequest) c.chatId,
];

void main() {
  testWidgets('the chat picked comes back, with Back to the one before', (
    tester,
  ) async {
    var d = await _launch(tester, FakeDaemon(_chats()));
    expect(d.selectedId, isNull);
    d
      ..select('kale')
      ..select('fern');
    await tester.pumpAndSettle();

    final fake = FakeDaemon(_chats());
    d = await _relaunch(tester, d, fake);
    expect(d.selectedId, 'fern');
    expect(d.place, isA<ChatPlace>());
    expect(d.chats['fern']!.loaded, isTrue);
    expect(d.canGoBack, isTrue);
    expect(d.canGoForward, isFalse);
    d.goBack();
    expect(d.selectedId, 'kale');
    expect(d.canGoForward, isTrue);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a restore reopens no more than a pick by hand', (tester) async {
    final byHand = FakeDaemon(_chats());
    var d = await _launch(tester, byHand);
    d.select('rose');
    await tester.pumpAndSettle();
    await closeView(tester, d);

    whereYouWere.value = const Where(chat: 'rose');
    final restored = FakeDaemon(_chats());
    d = await _launch(tester, restored);
    expect(d.selectedId, 'rose');
    expect(_reopens(restored), _reopens(byHand));
    expect(
      restored.calls.whereType<WakeChatRequest>(),
      isEmpty,
      reason: 'an asleep chat is never woken',
    );
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a chat deleted or archived meanwhile falls back to the '
      'place before it', (tester) async {
    var d = await _launch(tester, FakeDaemon(_chats()));
    d
      ..select('rose')
      ..select('kale')
      ..select('fern');
    await tester.pumpAndSettle();

    // From another Mac, while the app was away: fern deleted, kale
    // archived.
    final fake = FakeDaemon([
      for (final c in _chats())
        if (c.id != 'fern') c..archived = c.id == 'kale',
    ]);
    d = await _relaunch(tester, d, fake);
    expect(d.selectedId, 'rose');
    expect(d.canGoBack, isFalse);
    // The gone chat left the kept place, the archived one's visit stays.
    expect(whereYouWere.value!.chats, {'rose', 'kale'});
    await closeView(tester, d);

    // Nothing left to go back to: nothing picked, as at a first launch.
    d = await _relaunch(
      tester,
      await _launch(tester, FakeDaemon([chat('moss', 'claude', 'Rake')])),
      FakeDaemon([chat('moss', 'claude', 'Rake')]),
    );
    expect(d.selectedId, isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('GitHub with its chat behind it, and Settings on its page, '
      'come back', (tester) async {
    var d = await _launch(tester, FakeDaemon(_chats()));
    d
      ..select('kale')
      ..go(const GitHubPlace())
      ..openSettings(section: SettingsSection.appearance);
    await tester.pumpAndSettle();

    d = await _relaunch(tester, d, FakeDaemon(_chats()));
    expect(d.place, isA<GitHubPlace>());
    expect(d.selectedId, 'kale');
    expect(d.settingsOpen?.section, SettingsSection.appearance);
    d
      ..closeSettings()
      ..goBack();
    expect(d.place, isA<ChatPlace>());
    expect(d.selectedId, 'kale');
    await closeView(tester, d);
  }, variant: onMac);

  test('the visits kept are the last 50, and a gone chat leaves them', () {
    final many = Where(
      chat: 'v199',
      visits: [
        for (var i = 0; i < 200; i++) Visit(const ChatPlace(), chat: 'v$i'),
      ],
      at: 199,
    );
    final read = Where.read(many.json)!;
    expect(read.visits, hasLength(200));
    final kept = read.without({'v199', 'v198'});
    expect(kept.chat, isNull);
    expect(kept.visits.last.chat, 'v197');
    expect(kept.at, kept.visits.length - 1);
    expect(Where.read('wrong'), isNull);
    expect(Where.read({'visits': 3, 'at': 'x', 'view': 7})!.visits, isEmpty);
  });

  testWidgets('Settings’ folders come back while they are there', (
    tester,
  ) async {
    var d = await _launch(tester, FakeDaemon(_chats()));
    d
      ..showSkills('/Users/me/herbs', agent: 'codex')
      ..showMcp('/Users/me/gone');
    await tester.pumpAndSettle();
    folderThere = (f) => f != '/Users/me/gone';
    d = await _relaunch(tester, d, FakeDaemon(_chats()));
    expect(d.settingsOpen?.section, SettingsSection.mcp);
    expect(d.mcpFolder, isNull, reason: 'gone: the chat’s, as at first');
    expect(d.skillsFolder, '/Users/me/herbs');
    expect(d.skillsAgent, 'codex');
    await closeView(tester, d);
  }, variant: onMac);
}
