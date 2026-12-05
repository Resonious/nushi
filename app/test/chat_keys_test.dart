import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/keys/chat_keys.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/sidebar/arrangement.dart';

import 'fake_daemon.dart';
import 'harness.dart';

/// Two folders' chats and an archived one: the sidebar lists nushi's
/// (b, then a: the newest first), then site's (c), the archived (z) in
/// its collapsed group.
final List<Chat> _chats = [
  chat('a', 'claude', 'Fix the login redirect', age: 2),
  chat('b', 'codex', 'Bump the API version', age: 1),
  chat('c', 'claude', 'Release notes', folder: '/Users/me/site', age: 3),
  chat('z', 'claude', 'Old work')..archived = true,
];

Future<Daemon> _app(WidgetTester tester) async {
  viewport(tester, const Size(1200, 700));
  final d = await FakeDaemon(_chats).connect(tester);
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return d;
}

void main() {
  // The real fonts, as the header's fold is measured for: the test font's
  // square letters are half again as wide.
  setUpAll(loadFonts);

  testWidgets('holding ⌘ alone numbers the chats, the archived left out', (
    tester,
  ) async {
    await _app(tester);
    expect(chatOrder(tester.daemonOf()).map((c) => c.id), ['b', 'a', 'c']);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('⌘1'), findsNothing); // not yet: a shortcut, maybe
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('⌘1'), findsOneWidget);
    expect(find.text('⌘3'), findsOneWidget);
    expect(find.text('⌘4'), findsNothing); // z is archived
    // Top to bottom: b's row above a's above c's.
    final y = [
      for (final n in [1, 2, 3]) tester.getCenter(find.text('⌘$n')).dy,
    ];
    expect(y, orderedEquals([...y]..sort()));
    expect(
      tester.getCenter(find.text('⌘1')).dy,
      closeTo(tester.getCenter(find.text('Bump the API version')).dy, 3),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(find.text('⌘1'), findsNothing);
    tester.daemonOf().dispose();
  }, variant: onMac);

  testWidgets('a quick shortcut doesn’t show the numbers', (tester) async {
    await _app(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('⌘1'), findsNothing);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    tester.daemonOf().dispose();
  }, variant: onMac);

  testWidgets('⌘1–⌘9 open a chat; ⌥⌘↑ and ⌥⌘↓ step through them, wrapping', (
    tester,
  ) async {
    final d = await _app(tester);
    await press(tester, LogicalKeyboardKey.digit2, cmd: true);
    expect(d.selectedId, 'a');
    await press(
      tester,
      LogicalKeyboardKey.digit9,
      cmd: true,
    ); // no ninth: stays
    expect(d.selectedId, 'a');
    await press(tester, LogicalKeyboardKey.arrowDown, cmd: true, alt: true);
    expect(d.selectedId, 'c');
    await press(
      tester,
      LogicalKeyboardKey.arrowDown,
      cmd: true,
      alt: true,
    ); // wraps
    expect(d.selectedId, 'b');
    await press(
      tester,
      LogicalKeyboardKey.arrowUp,
      cmd: true,
      alt: true,
    ); // and back
    expect(d.selectedId, 'c');
    await press(tester, LogicalKeyboardKey.digit1, cmd: true);
    expect(d.selectedId, 'b');
    d.dispose();
  }, variant: onMac);

  testWidgets('from the Jira view too, which takes ⌥⌘ for its lists', (
    tester,
  ) async {
    final d = await _app(tester);
    d.go(const JiraPlace());
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.digit3, cmd: true);
    expect(d.selectedId, 'c');
    expect(d.place, const ChatPlace());
    d.dispose();
  }, variant: onMac);

  // Under None, the one group is headed "Chats" only below Pinned or a
  // section; without its header it can't be collapsed, so a collapse kept
  // from before leaves its chats in the order the keys go through.
  testWidgets('None’s group, collapsed, then without its header', (
    tester,
  ) async {
    final d = await _app(tester);
    sidebarGroupBy.value = GroupBy.none;
    d.chats['c']!.pin = 1;
    d.listChanged();
    await tester.pumpAndSettle();
    expect(find.text('Chats'), findsOneWidget);
    sidebarCollapsed.toggle('none');
    await tester.pumpAndSettle();
    expect(chatOrder(d).map((c) => c.id), ['c']);
    d.chats['c']!.pin = 0;
    d.listChanged();
    await tester.pumpAndSettle();
    expect(find.text('Chats'), findsNothing);
    expect(find.text('Release notes'), findsOneWidget);
    expect(chatOrder(d).map((c) => c.id), ['b', 'a', 'c']);
    d.dispose();
  }, variant: onMac);
}

extension on WidgetTester {
  Daemon daemonOf() => widget<NushiApp>(find.byType(NushiApp)).daemon;
}
