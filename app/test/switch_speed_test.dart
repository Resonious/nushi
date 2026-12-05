import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat_header.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/sidebar/sidebar.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/items.dart';
import 'package:nushi/transcript/transcript.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'long_chat.dart';

/// The app on two long chats (about 300 items each), Alpha shown.
Future<Daemon> _twoLongChats(
  WidgetTester tester, {
  double width = 1700,
  Brightness? brightness,
}) async {
  viewport(tester, Size(width, 1000), brightness: brightness);
  final a = chat('a', 'claude', 'Alpha long chat');
  final b = chat('b', 'claude', 'Beta long chat', age: 5);
  final items = {'a': longChat('a'), 'b': longChat('b')};
  final fake = FakeDaemon([a, b])
    ..answer = (input) => input is GetChatRequest
        ? GetChatResponse(
            chat: input.chatId == 'a' ? a : b,
            items: items[input.chatId],
          )
        : null;
  final d = await fake.connect(tester);
  d.select('a');
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return d;
}

Finder _row(String title) =>
    find.descendant(of: find.byType(Sidebar), matching: find.text(title));

/// The fill of [title]'s row in the sidebar.
Color? _rowColor(WidgetTester tester, String title) {
  final tap = find.ancestor(of: _row(title), matching: find.byType(Tap));
  final box = tester.widget<Container>(
    find.descendant(of: tap.first, matching: find.byType(Container)).first,
  );
  return (box.decoration! as BoxDecoration).color;
}

int _items() => find.byType(ItemView, skipOffstage: false).evaluate().length;

void main() {
  setUpAll(loadFonts);

  testWidgets('a long chat opens on its last entries, its header and row '
      'at once; the rest fills in over the next frames', (tester) async {
    final d = await _twoLongChats(tester);
    final all = _items();
    expect(all, 81, reason: 'every message of Alpha, once filled in');

    // A click: a finger's tap in a list shows its press a moment longer.
    await tester.tap(_row('Beta long chat'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    final t = NushiTheme.of(tester.element(find.byType(Sidebar))).t;
    expect(_rowColor(tester, 'Beta long chat'), t.accentSoft);
    expect(
      find.descendant(
        of: find.byType(ChatHeader),
        matching: find.text('Beta long chat'),
      ),
      findsOneWidget,
    );
    expect(_items(), lessThanOrEqualTo(Transcript.firstEntries));

    // Each frame after it adds a bounded number, until all of it is there.
    var was = _items();
    while (true) {
      await tester.pump();
      final now = _items();
      expect(now - was, lessThanOrEqualTo(Transcript.moreEntries));
      if (now == was) break;
      was = now;
    }
    expect(_items(), all);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a row shows the press as the pointer goes down, before the '
      'click ends', (tester) async {
    final d = await _twoLongChats(tester);
    final t = NushiTheme.of(tester.element(find.byType(Sidebar))).t;
    final press = await tester.startGesture(
      tester.getCenter(_row('Beta long chat')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(_rowColor(tester, 'Beta long chat'), t.pressed);
    expect(d.selectedId, 'a', reason: 'it opens on the click');
    await press.up();
    await tester.pump();
    expect(d.selectedId, 'b');
    expect(_rowColor(tester, 'Beta long chat'), t.accentSoft);
    await tester.pumpAndSettle();
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a long chat stays at its bottom in every frame it fills in', (
    tester,
  ) async {
    final d = await _twoLongChats(tester);
    await tester.tap(_row('Beta long chat'));
    // After layout and paint, ahead of any callback that runs after a frame.
    final painted = <double>[];
    var watching = true;
    tester.binding.addPersistentFrameCallback((_) {
      if (!watching) return;
      final p = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(Transcript),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      painted.add(p.maxScrollExtent - p.pixels);
    });
    var was = 0;
    while (true) {
      await tester.pump();
      final now = _items();
      if (now == was) break;
      was = now;
    }
    watching = false;
    expect(painted.length, greaterThan(2), reason: 'it fills in over frames');
    expect(painted, everyElement(moreOrLessEquals(0)));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('scrolled up while it fills in, what shows stays put', (
    tester,
  ) async {
    final d = await _twoLongChats(tester);
    await tester.tap(_row('Beta long chat'));
    await tester.pump();
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, 120),
    );
    await tester.pump();
    final reply = find.textContaining('What turn 26 found', findRichText: true);
    final y = tester.getTopLeft(reply).dy;
    await tester.pumpAndSettle();
    expect(_items(), 81);
    expect(tester.getTopLeft(reply).dy, moreOrLessEquals(y, epsilon: 1));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('only the chats picked last keep their items; one let go '
      'loads again when picked', (tester) async {
    final chats = [for (var i = 0; i < 8; i++) chat('c$i', 'claude', 'C$i')];
    final asked = <String>[];
    final fake = FakeDaemon(chats)
      ..answer = (input) {
        if (input is! GetChatRequest) return null;
        asked.add(input.chatId);
        return GetChatResponse(
          chat: chats.firstWhere((c) => c.id == input.chatId),
          items: longChat(input.chatId, turns: 1),
        );
      };
    final d = await fake.connect(tester);
    for (final c in chats) {
      d.select(c.id);
      await tester.pump();
    }
    final loaded = [
      for (final c in chats)
        if (d.chats[c.id]!.loaded) c.id,
    ];
    expect(loaded, ['c2', 'c3', 'c4', 'c5', 'c6', 'c7']);
    expect(d.chats['c0']!.items, isEmpty);

    asked.clear();
    d.select('c0');
    await tester.pump();
    expect(asked, ['c0']);
    expect(d.chats['c0']!.items, isNotEmpty);
    expect(d.chats['c2']!.loaded, isFalse, reason: 'the longest unseen');
    d.select('c3'); // still kept: not asked again
    await tester.pump();
    expect(asked, ['c0']);
    d.dispose();
  });
}
