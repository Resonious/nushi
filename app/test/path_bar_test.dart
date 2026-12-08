import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/path_bar.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show Chat;
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'scope_bar_fixture.dart';

/// The segments a path bar shows, in order ("…" among them).
List<String> _shown(WidgetTester tester) => [
  for (final e
      in find
          .descendant(of: find.byType(PathBar), matching: find.byType(Text))
          .evaluate())
    (e.widget as Text).data!,
];

void main() {
  setUpAll(loadFonts);

  test('segments: each folder from the root; the root; no folder', () {
    expect(pathSegments(tallyFolder), ['Users', 'me', 'Developer', 'tally']);
    expect(pathSegments('/'), ['/']);
    expect(pathSegments('/tmp/scratch-1', scratch: true), ['No folder']);
  });

  group('segmentsThatFit', () {
    // Each segment 10 a letter, the last 20, 5 between.
    double width(String s, {required bool last}) =>
        s.length * (last ? 20.0 : 10.0);
    List<String> fit(List<String> s, double room) =>
        segmentsThatFit(s, width, room, between: 5);
    const path = ['Users', 'me', 'Developer', 'tally'];

    test('all where all fit', () {
      // 50 + 20 + 90 + 100 and three gaps.
      expect(fit(path, 275), path);
    });
    test('the middle into one "…", the first and as many of the end as '
        'fit', () {
      expect(fit(path, 274), ['Users', pathGap, 'Developer', 'tally']);
      expect(fit(path, 200), ['Users', pathGap, 'tally']);
    });
    test('short of room for the first, "…" and the last; then the last '
        'alone', () {
      expect(fit(path, 150), [pathGap, 'tally']);
      expect(fit(path, 80), ['tally']);
    });
    test('one segment stays as it is', () {
      expect(fit(['tally'], 10), ['tally']);
    });
  });

  Future<Daemon> bar(
    WidgetTester tester,
    double width, {
    String folder = tallyFolder,
    List<Chat>? chats,
    ValueChanged<String>? onShow,
  }) async {
    final fake = FakeDaemon(
      chats ?? [chat('a', 'claude', 'Tide', folder: folder)],
    );
    final d = await fake.connect(tester);
    viewport(tester, Size(width, 500));
    await tester.pumpWidget(
      themed(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: PathBar(d, folder, onShow: onShow ?? (_) {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return d;
  }

  testWidgets('wide: a filled field its place’s width, the folder icon, '
      'every folder with a chevron between, the last strong, the ▾ at its '
      'end', (tester) async {
    final d = await bar(tester, 500);
    expect(_shown(tester), ['Users', 'me', 'Developer', 'tally']);
    final field = tester.getRect(find.byType(MenuField));
    expect(field.width, 500);
    expect(field.height, ControlSize.regular.height);
    expect(
      find.descendant(
        of: find.byType(PathBar),
        matching: find.byIcon(Icons.chevron_right),
      ),
      findsNWidgets(3),
    );
    final caret = tester.getRect(find.byIcon(Icons.keyboard_arrow_down));
    expect(field.right - caret.right, lessThan(ControlSize.regular.pad));
    final last = tester.widget<Text>(find.text('tally'));
    final first = tester.widget<Text>(find.text('Users'));
    expect(last.style!.fontWeight, FontWeight.w500);
    expect(last.style!.color, isNot(first.style!.color));
    d.dispose();
  });

  for (final width in [240.0, 200.0, 150.0, 110.0]) {
    testWidgets('narrow, ${width.toInt()} wide: the middle folders go into '
        '"…", the last kept whole, nothing overflowing', (tester) async {
      final d = await bar(tester, width);
      final shown = _shown(tester);
      expect(shown.last, 'tally');
      // At the narrowest the last alone.
      expect(shown.length, width < 150 ? 1 : greaterThan(1));
      if (shown.length > 1) expect(shown, contains(pathGap));
      expect(tester.getRect(find.text('tally')).right, lessThan(width));
      d.dispose();
    });
  }

  testWidgets('a long last folder is cut at its end, the field its width, '
      'nothing overflowing', (tester) async {
    for (final width in [700.0, 360.0, 200.0]) {
      final d = await bar(tester, width, folder: longFolder);
      final name = find.text(longFolder.split('/').last);
      expect(name, findsOneWidget);
      expect(tester.getRect(name).right, lessThan(width));
      expect(tester.getRect(find.byType(MenuField)).width, width);
      d.dispose();
    }
  });

  for (final (name, folder, chats, shown) in [
    ('the home folder', '/Users/me', null, ['Users', 'me']),
    ('the root folder', '/', null, ['/']),
    (
      'a scratch folder',
      '/tmp/scratch-1',
      [
        chat('s', 'claude', 'Scratch', folder: '/tmp/scratch-1')
          ..scratch = true,
      ],
      ['No folder'],
    ),
  ]) {
    testWidgets('$name, narrow and wide, overflows nothing', (tester) async {
      for (final width in [120.0, 700.0]) {
        final d = await bar(tester, width, folder: folder, chats: chats);
        expect(_shown(tester).last, shown.last);
        if (width > 120) expect(_shown(tester), shown);
        d.dispose();
      }
    });
  }

  testWidgets('Tab reaches it, Space and Enter open its menu; it keeps its '
      'size open', (tester) async {
    final d = await bar(tester, 500);
    final before = tester.getSize(find.byType(MenuField));
    for (final key in [LogicalKeyboardKey.space, LogicalKeyboardKey.enter]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(find.text('Choose folder…'), findsOneWidget);
      expect(tester.getSize(find.byType(MenuField)), before);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Choose folder…'), findsNothing);
    }
    d.dispose();
  });

  testWidgets('a recent folder picked is shown', (tester) async {
    String? shown;
    final d = await bar(
      tester,
      500,
      chats: [
        chat('a', 'claude', 'Tide', folder: tallyFolder),
        chat(
          'b',
          'claude',
          'Ledger',
          folder: '/Users/me/harbor-ledger',
          age: 1,
        ),
      ],
      onShow: (f) => shown = f,
    );
    await tester.tap(find.byType(MenuField));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('harbor-ledger'));
    await tester.pumpAndSettle();
    expect(shown, '/Users/me/harbor-ledger');
    d.dispose();
  });

  for (final (name, count, shown) in [
    ('no recent folder', 0, 0),
    ('one recent folder', 1, 1),
    ('many recent folders', 12, 8),
  ]) {
    testWidgets('the folder menu with $name: $shown, then Choose folder…', (
      tester,
    ) async {
      final d = await bar(
        tester,
        500,
        chats: [
          for (var i = 0; i < count; i++)
            chat(
              'c$i',
              'claude',
              'Chat $i',
              folder: '/Users/me/proj-$i',
              age: i,
            ),
        ],
      );
      await tester.tap(find.byType(MenuField));
      await tester.pumpAndSettle();
      expect(find.text('Choose folder…'), findsOneWidget);
      expect(find.textContaining('proj-'), findsNWidgets(shown));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      d.dispose();
    });
  }
}
