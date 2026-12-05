import 'package:fixnum/fixnum.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat_find.dart';
import 'package:nushi/controls/transcript_find.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/jump_chip.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'long_chat.dart';

// ⌘F's jump: the current match in view, whatever its distance, on a chat
// thousands of lines long. Its marks are in find_marks_test.dart.

/// The app on chat c with [items]; [settle] lets it fill in first.
Future<Daemon> _app(
  WidgetTester tester,
  List<Item> items, {
  bool settle = true,
}) async {
  viewport(tester, const Size(1400, 900));
  showDetails.value = false;
  final c = chat('c', 'claude', 'Long');
  final fake = FakeDaemon([c])..chatItems['c'] = items;
  final d = await fake.connect(tester);
  d.select('c');
  await tester.pumpWidget(NushiApp(daemon: d));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return d;
}

Future<void> _type(WidgetTester tester, String query) async {
  await press(tester, LogicalKeyboardKey.keyF, cmd: true, settle: false);
  await tester.pump();
  await tester.enterText(
    find.descendant(
      of: find.byType(FindBar),
      matching: find.byType(EditableText),
    ),
    query,
  );
  await tester.pump(ChatFind.pause); // typing pauses, then it looks
  await tester.pumpAndSettle();
}

/// Where the [n]th [word] is on screen, of those laid out.
Rect _rect(WidgetTester tester, String word, {int n = 0}) {
  var left = n;
  for (final p in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final text = p.text.toPlainText(includeSemanticsLabels: false);
    for (final m in word.allMatches(text)) {
      if (left-- > 0) continue;
      final box = p
          .getBoxesForSelection(
            TextSelection(baseOffset: m.start, extentOffset: m.end),
          )
          .first
          .toRect();
      return box.shift(p.localToGlobal(Offset.zero));
    }
  }
  throw StateError('no $word laid out');
}

/// The transcript's box on screen.
Rect _list(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byType(SelectionArea),
        matching: find.byType(Scrollable),
      )
      .first,
);

void _inView(WidgetTester tester, String word, {int n = 0}) {
  final at = _rect(tester, word, n: n);
  final list = _list(tester);
  expect(at.top, greaterThanOrEqualTo(list.top), reason: '$at in $list');
  expect(at.bottom, lessThanOrEqualTo(list.bottom), reason: '$at in $list');
}

/// [lines] lines of prose, with needle on the given ones.
String _long(int lines, Set<int> needles) => [
  for (var i = 0; i < lines; i++) ...[
    if (i % 12 == 0) '',
    if (needles.contains(i)) 'A needle here' else 'Plain line $i',
  ],
].join('\n');

/// The transcript's scroll.
ScrollPosition _scroll(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(SelectionArea),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

var _seq = 1000;

/// [n] more of the agent's messages come in, as the daemon sends them.
Future<void> _stream(WidgetTester tester, Daemon d, int n) async {
  final chat = d.chats['c']!;
  for (var i = 0; i < n; i++) {
    chat.apply(
      EventsResponse(
        chatId: 'c',
        seq: Int64(_seq++),
        item: ItemEvent(
          item: agentSays('s$_seq', 'Streamed words.\n\n${'More. ' * 40}'),
          index: chat.items.length,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadFonts);

  testWidgets('a long chat, filled in: typing goes to the match at its top', (
    tester,
  ) async {
    final d = await _app(tester, [
      agentSays('top', 'The needle is here, far above.'),
      ...longChat('a', turns: 40),
    ]);
    await _type(tester, 'needle');
    expect(find.text('1 of 1'), findsOne);
    _inView(tester, 'needle');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a long chat still filling in: typing goes to the match', (
    tester,
  ) async {
    final d = await _app(tester, [
      agentSays('top', 'The needle is here, far above.'),
      ...longChat('a', turns: 40),
    ], settle: false);
    await _type(tester, 'needle');
    _inView(tester, 'needle');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a long chat still filling in: a match halfway up', (
    tester,
  ) async {
    final d = await _app(tester, [
      ...longChat('a', turns: 20),
      agentSays('mid', 'The needle is here, halfway.'),
      ...longChat('b', turns: 20),
    ], settle: false);
    await _type(tester, 'needle');
    _inView(tester, 'needle');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a match deep in a long message comes into view itself', (
    tester,
  ) async {
    final d = await _app(tester, [
      agentSays('m', _long(400, {350})),
      ...longChat('a', turns: 4),
    ]);
    await _type(tester, 'needle');
    _inView(tester, 'needle');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('⏎ goes on to the older match in the same long message', (
    tester,
  ) async {
    final d = await _app(tester, [
      agentSays('m', _long(400, {20, 350})),
      ...longChat('a', turns: 4),
    ]);
    await _type(tester, 'needle');
    _inView(tester, 'needle', n: 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    _inView(tester, 'needle');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a chat at its end with a word in its last message and far '
      'above: typing makes the last one current and moves nothing', (
    tester,
  ) async {
    final d = await _app(tester, [
      agentSays('top', 'The needle is here, far above.'),
      ...longChat('a', turns: 30),
      agentSays('end', 'And the needle again, just now.'),
    ]);
    final s = _scroll(tester);
    expect(s.pixels, s.maxScrollExtent, reason: 'it opens at its end');
    final before = s.pixels;
    await _type(tester, 'needle');
    expect(d.chats['c']!.find.current, startsWith('end '));
    expect(find.text('1 of 2'), findsOne);
    expect(s.pixels, before, reason: 'no jump up the chat');
    _inView(tester, 'needle again');
    await closeView(tester, d);
  }, variant: onMac);

  // Each way the query changes while it has matches: none of them takes
  // the view up the chat, the newest match current throughout.
  for (final (how, first, then) in [
    ('its case alone', 'needle', ['Needle']),
    ('a letter more', 'needl', ['needle']),
    ('a letter fewer', 'needle', ['needl']),
    ('cleared and typed again', 'needle', ['', 'needle']),
  ]) {
    testWidgets('a chat at its end: the query changing by $how keeps the '
        'newest match current and moves nothing', (tester) async {
      final d = await _app(tester, [
        agentSays('top', 'The needle is here, far above.'),
        ...longChat('a', turns: 30),
        agentSays('end', 'And the needle again, just now.'),
      ]);
      final s = _scroll(tester);
      final before = s.pixels;
      await _type(tester, first);
      expect(d.chats['c']!.find.current, startsWith('end '));
      expect(s.pixels, before);
      final field = find.descendant(
        of: find.byType(FindBar),
        matching: find.byType(EditableText),
      );
      for (final q in then) {
        await tester.enterText(field, q);
        await tester.pump(ChatFind.pause);
        await tester.pumpAndSettle();
        expect(s.pixels, before, reason: '"$q": no jump up the chat');
      }
      expect(d.chats['c']!.find.current, startsWith('end '));
      expect(find.text('1 of 2'), findsOne);
      _inView(tester, 'needle again');
      await closeView(tester, d);
    }, variant: onMac);
  }

  for (final b in Brightness.values) {
    for (final width in [1700.0, 720.0]) {
      renderTest('renders: the newest match current (${b.name}, $width)', (
        tester,
      ) async {
        final d = await _app(tester, [
          agentSays('top', 'The needle is here, far above.'),
          ...longChat('a', turns: 12),
          agentSays('end', 'And the needle again, just now.'),
        ]);
        viewport(tester, Size(width, 900), brightness: b);
        await tester.pumpAndSettle();
        await _type(tester, 'needle');
        await render(
          tester,
          find.byType(NushiApp),
          'find-newest-${b.name}-${width.toInt()}',
        );
        await closeView(tester, d);
      }, variant: onMac);
    }
  }

  testWidgets('⏎ from the newest goes up through each older match, '
      'counted 1, 2, 3, and from the oldest round to the newest, far below', (
    tester,
  ) async {
    final d = await _app(tester, [
      agentSays('top', 'A needle at the top.'),
      ...longChat('a', turns: 15),
      agentSays('mid', 'A needle halfway.'),
      ...longChat('b', turns: 15),
      agentSays('end', 'A needle at the end.'),
    ]);
    await _type(tester, 'needle');
    expect(find.text('1 of 3'), findsOne);
    _inView(tester, 'needle at the end');
    for (final (count, where) in [
      ('2 of 3', 'needle halfway'),
      ('3 of 3', 'needle at the top'),
      ('1 of 3', 'needle at the end'),
    ]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text(count), findsOne, reason: '⏎ goes older');
      _inView(tester, where);
    }
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a match that shows stays where it is', (tester) async {
    final d = await _app(tester, [
      ...longChat('a', turns: 10),
      agentSays('m', 'A needle just above the end.'),
      agentSays('n', 'The last words of the chat.'),
    ]);
    final before = _scroll(tester).pixels;
    await _type(tester, 'needle');
    expect(_scroll(tester).pixels, before);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a match under the find bar is brought out from under it', (
    tester,
  ) async {
    final d = await _app(tester, [
      agentSays('l', 'Lines.\n\n${'Words to the far right and more. ' * 400}'),
      ...longChat('a', turns: 4),
    ]);
    await _type(tester, 'far right');
    final bar = tester.getRect(find.byType(FindBar));
    final at = _rect(tester, 'far right');
    expect(at.overlaps(bar), isFalse, reason: '$at under $bar');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("a chat's first message, right under the find bar, comes out "
      'from under it', (tester) async {
    final d = await _app(tester, [
      Item(
        id: 'u',
        kind: ItemKind.ITEM_KIND_USER_MESSAGE,
        text: 'Find the needle.',
      ),
      ...longChat('a', turns: 8),
    ]);
    await _type(tester, 'needle');
    final bar = tester.getRect(find.byType(FindBar));
    final at = _rect(tester, 'needle');
    expect(at.overlaps(bar), isFalse, reason: '$at under $bar');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("a match off a code block's right edge comes into view", (
    tester,
  ) async {
    final wide = 'wide ' * 300;
    final d = await _app(tester, [
      agentSays('c', 'Code:\n\n```\n$wide needle\n```'),
      ...longChat('a', turns: 10),
    ]);
    await _type(tester, 'needle');
    final at = _rect(tester, 'needle');
    final list = _list(tester);
    expect(at.right, lessThanOrEqualTo(list.right));
    expect(at.left, greaterThanOrEqualTo(list.left));
    _inView(tester, 'needle');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a streaming chat stays where a jump put it, until the user '
      'goes back to the bottom', (tester) async {
    final d = await _app(tester, [
      agentSays('top', 'The needle is here, far above.'),
      ...longChat('a', turns: 20),
    ]);
    await _type(tester, 'needle');
    final at = _scroll(tester).pixels;
    await _stream(tester, d, 3);
    expect(_scroll(tester).pixels, at);
    _inView(tester, 'needle');
    await tester.tap(find.byType(JumpChip));
    await tester.pumpAndSettle();
    final s = _scroll(tester);
    expect(s.pixels, s.maxScrollExtent);
    await _stream(tester, d, 1);
    expect(s.pixels, s.maxScrollExtent);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("a jump to the very bottom doesn't follow it from there", (
    tester,
  ) async {
    final d = await _app(tester, [
      agentSays('top', 'A needle at the top.'),
      ...longChat('a', turns: 20),
      agentSays('end', 'A needle at the end.'),
    ]);
    await _type(tester, 'needle');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter); // up to the top
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.enter, shift: true); // and back
    await tester.pumpAndSettle();
    final s = _scroll(tester);
    expect(s.pixels, s.maxScrollExtent, reason: 'the last match is at the end');
    final at = s.pixels;
    await _stream(tester, d, 2);
    expect(s.pixels, at);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a jump the follower would pull back as the chat fills in', (
    tester,
  ) async {
    final d = await _app(tester, [
      ...longChat('a', turns: 20),
      agentSays('mid', 'The needle is here, halfway.'),
      ...longChat('b', turns: 20),
    ], settle: false);
    await _type(tester, 'needle');
    final at = _scroll(tester).pixels;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(_scroll(tester).pixels, at);
    await closeView(tester, d);
  }, variant: onMac);
}
