import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/composer/reply_cards.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/transcript.dart';

import 'fake_daemon.dart';
import 'harness.dart';

const _answer =
    'The timestamp is parsed once when the chat loads and kept as a '
    'DateTime, so sorting the sidebar compares instants rather than strings. '
    'Formatting happens only where a row shows it, in the reader’s time zone.';

const _quote = 'kept as a DateTime';

/// The app [size] on a chat whose agent explained something, the agent's
/// message at the top of the transcript or, [low], under a few others.
Future<(FakeDaemon, Future<void> Function())> _open(
  WidgetTester tester, {
  Size size = const Size(1700, 620),
  Brightness brightness = Brightness.dark,
  bool low = false,
}) async {
  showDetails.value = false;
  final c = chat('c', 'claude', 'Timestamps in the sidebar');
  final fake = FakeDaemon([c])
    ..chatItems['c'] = [
      Item(
        id: 'u1',
        kind: ItemKind.ITEM_KIND_USER_MESSAGE,
        text: 'Why does the sidebar sort chats by their time?',
      ),
      if (low)
        for (var i = 0; i < 6; i++)
          Item(
            id: 'f$i',
            kind: ItemKind.ITEM_KIND_AGENT_MESSAGE,
            text: 'Looking at `sidebar.dart` and `chat.dart`, part $i.',
          ),
      Item(id: 'm1', kind: ItemKind.ITEM_KIND_AGENT_MESSAGE, text: _answer),
    ];
  final d = await openApp(tester, fake, size: size, brightness: brightness);
  return (
    fake,
    () async {
      await closeView(tester, d);
    },
  );
}

/// Selects [_quote] in the agent's message with the mouse and, [open],
/// opens the reply box on it; where the selection starts.
Future<Offset> _reply(WidgetTester tester, {bool open = true}) async {
  final text = find.textContaining('kept as a', findRichText: true).last;
  final para = tester.renderObject<RenderParagraph>(text);
  final whole = para.text.toPlainText();
  final from = whole.indexOf(_quote);
  // A character's box's left or right edge, at its middle.
  Offset at(int i, {bool right = false}) {
    final box = para
        .getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1))
        .first
        .toRect();
    return para.localToGlobal(
      Offset(right ? box.right - 1 : box.left + 1, box.center.dy),
    );
  }

  final drag = await tester.startGesture(
    at(from),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await drag.moveTo(at(from + _quote.length - 1, right: true));
  await tester.pump();
  await drag.up();
  await tester.pumpAndSettle();
  if (!open) return at(from);
  await tester.tap(find.text('Reply'));
  await tester.pumpAndSettle();
  expect(find.byType(ReplyBox), findsOneWidget);
  return at(from);
}

Finder get _field => find.descendant(
  of: find.byType(ReplyBox),
  matching: find.byType(TextField),
);

/// Shift-Enter in the reply: Nushi starts the line itself (`isSendKey`),
/// and nothing is sent.
Future<void> _shiftEnter(WidgetTester tester) async {
  final was = tester.widget<TextField>(_field).controller!.text;
  await press(tester, LogicalKeyboardKey.enter, shift: true, settle: false);
  expect(find.byType(ReplyBox), findsOneWidget, reason: 'not sent');
  expect(tester.widget<TextField>(_field).controller!.text, '$was\n');
}

Future<void> _type(WidgetTester tester, List<String> lines) async {
  for (final (i, line) in lines.indexed) {
    if (i > 0) await _shiftEnter(tester);
    final was = tester.widget<TextField>(_field).controller!.text;
    await tester.enterText(_field, '$was$line');
    await tester.pump();
  }
}

const _lines = [
  'Why a DateTime and not the string as it comes?',
  'Strings in ISO order sort the same, and need no parsing.',
  'Or is it for the time zone?',
  'Couldn’t we just put the time into a string or something?',
];

void main() {
  setUpAll(loadFonts);

  testWidgets('Esc goes to onCancel when one is given, else closes; a '
      'reply handed over closes', (tester) async {
    final replies = <Reply>[];
    var closed = 0;
    var cancelled = 0;
    Future<void> show({required bool cancels}) => tester.pumpWidget(
      themed(
        ReplyBox(
          key: ValueKey(cancels),
          quote: 'The queue drains every minute.',
          onReply: replies.add,
          onClose: () => closed++,
          onCancel: cancels ? () => cancelled++ : null,
        ),
      ),
    );
    await show(cancels: true);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect((closed, cancelled), (0, 1));
    await tester.enterText(find.byType(TextField), 'Why a minute?');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(replies.single.text, 'Why a minute?');
    expect((closed, cancelled), (1, 1));

    await show(cancels: false);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect((closed, cancelled), (2, 1));
  });

  testWidgets('R on a selection opens the reply box on it, empty; with a '
      'modifier, or with nothing selected, it opens none, and is typed in '
      'the chat’s box (ADR 0121)', (tester) async {
    final (fake, close) = await _open(tester);
    String box() => tester
        .widget<EditableText>(
          find
              .descendant(
                of: find.byType(Composer),
                matching: find.byType(EditableText),
              )
              .first,
        )
        .controller
        .text;
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsNothing);
    expect(box(), 'r');
    await _reply(tester, open: false);
    await press(tester, LogicalKeyboardKey.keyR, shift: true);
    expect(find.byType(ReplyBox), findsNothing);
    // The test's key carries no shifted character.
    expect(box().toLowerCase(), 'rr');
    // Selected again, the transcript has the focus back.
    await _reply(tester, open: false);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ReplyBox),
        matching: find.textContaining(_quote),
      ),
      findsWidgets,
    );
    expect(tester.widget<TextField>(_field).controller!.text, isEmpty);
    expect(tester.widget<TextField>(_field).focusNode!.hasFocus, isTrue);
    await close();
  }, variant: onMac);

  testWidgets('Shift-Enter starts a line, the box grows upward from where '
      'it opened, and Enter sends the reply with its lines', (tester) async {
    final (fake, end) = await _open(tester, low: true);
    final selection = await _reply(tester);
    final box = find.byType(ReplyBox);
    final first = tester.getRect(box);
    expect(first.bottom, lessThan(selection.dy), reason: 'above the selection');

    await _type(tester, _lines.sublist(0, 1));
    var last = tester.getRect(box);
    expect(last.bottom, first.bottom);
    for (final line in _lines.skip(1)) {
      await _type(tester, ['', line]); // Shift-Enter, then the line
      final now = tester.getRect(box);
      expect(now.bottom, first.bottom, reason: 'its bottom stays');
      expect(now.top, lessThan(last.top), reason: 'it grows upward');
      last = now;
    }
    // The send button beside the last line, at the box's bottom right.
    final send = tester.getRect(find.byTooltip('Add to the message\u2002⏎'));
    expect(send.bottom, closeTo(last.bottom, 8));
    expect(send.right, closeTo(last.right, 8));

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsNothing);
    // Its card shows the lines run on.
    expect(find.text(_lines.join(' ')), findsOneWidget);

    // The composer has it as a card; Enter there sends it, lines and all.
    await tester.tap(
      find.descendant(
        of: find.byType(Composer),
        matching: find.byType(TextField),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final sent = fake.calls.whereType<SendPromptRequest>().single;
    expect(
      sent.text,
      withReplies([(quote: _quote, text: _lines.join('\n'), from: '')], ''),
    );
    expect(splitReplies(sent.text).$1.single.text, _lines.join('\n'));
    await end();
  }, variant: onMac);

  testWidgets('a click in the composer clears the selection and its toolbar', (
    tester,
  ) async {
    final (_, end) = await _open(tester);
    await _reply(tester, open: false);
    expect(find.byType(SelectionToolbar), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(Composer),
        matching: find.byType(TextField),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SelectionToolbar), findsNothing);
    await end();
  }, variant: onMac);

  testWidgets('a short window keeps the box inside, its field scrolling', (
    tester,
  ) async {
    final (_, end) = await _open(tester, size: const Size(720, 300));
    await _reply(tester);
    await tester.enterText(
      _field,
      [for (var i = 1; i <= 12; i++) 'Line $i of a long reply'].join('\n'),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final view = tester.getRect(find.byType(Transcript));
    final box = tester.getRect(find.byType(ReplyBox));
    expect(box.top, greaterThanOrEqualTo(view.top));
    expect(box.bottom, lessThanOrEqualTo(view.bottom));
    expect(box.right, lessThanOrEqualTo(view.right));
    await end();
  }, variant: onMac);

  // The reply box is placed in the transcript's whole box, not the strip a
  // short chat's few messages fill: there it was cut to that strip's height.
  testWidgets('on a short chat the box grows past the messages, every line '
      'showing', (tester) async {
    final (_, end) = await _open(tester, size: const Size(1400, 900));
    await _reply(tester);
    final messages = tester.getRect(find.byType(SelectionArea));
    await tester.enterText(
      _field,
      [for (var i = 1; i <= 8; i++) 'Line $i of a long reply'].join('\n'),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byType(ReplyBox)).height,
      greaterThan(messages.height),
    );
    final lines = find.descendant(
      of: find.byType(ReplyBox),
      matching: find.byType(Scrollable),
    );
    expect(
      tester.state<ScrollableState>(lines.first).position.maxScrollExtent,
      0,
      reason: 'every line shows',
    );
    await end();
  }, variant: onMac);

  for (final (name, brightness) in [
    ('dark', Brightness.dark),
    ('light', Brightness.light),
  ]) {
    testWidgets('golden, the reply box with four lines, $name', (tester) async {
      final (_, end) = await _open(tester, brightness: brightness, low: true);
      await _reply(tester);
      await tester.enterText(_field, _lines.join('\n'));
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus(); // no caret blinking
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(ReplyBox),
        matchesGoldenFile('goldens/reply_box_$name.png'),
      );
      await end();
    }, variant: onMac);
  }

  // The whole window, wide and narrow, with the box open on a long reply
  // that wraps: inside the transcript, nothing cut.
  for (final width in [1700.0, 720.0]) {
    testWidgets('the window ${width.round()} wide with a long reply', (
      tester,
    ) async {
      final (_, end) = await _open(tester, size: Size(width, 620), low: true);
      await _reply(tester);
      await tester.enterText(_field, _lines.join(' '));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final view = tester.getRect(find.byType(Transcript));
      final box = tester.getRect(find.byType(ReplyBox));
      expect(box.left, greaterThanOrEqualTo(view.left));
      expect(box.right, lessThanOrEqualTo(view.right));
      expect(box.top, greaterThanOrEqualTo(view.top));
      await end();
    }, variant: onMac);
  }

  testWidgets('a reply edited from its card grows too: Shift-Enter starts '
      'a line, Enter saves it', (tester) async {
    final replies = Replies([(quote: _quote, text: _lines.first, from: '')]);
    await tester.pumpWidget(themed(ReplyCards(replies, onDone: () {})));
    await tester.tap(find.text(_lines.first));
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    final one = tester.getSize(field).height;
    await press(tester, LogicalKeyboardKey.enter, shift: true, settle: false);
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'not saved');
    await tester.enterText(field, _lines.join('\n'));
    await tester.pump();
    // Four lines: three more lines' height than the one (a field's
    // padding is in both).
    expect(tester.getSize(field).height, greaterThan(one + 3 * 17));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(replies.value.single.text, _lines.join('\n'));
  }, variant: onMac);

  testWidgets('a short rule parts a message’s cards from its typed text, '
      'and the end’s line never shows', (tester) async {
    const card = (
      quote: '`cmd/server/main.go`, line 48:\n```go\ntracer := New(\n```',
      text: 'Should this be tracerClient?',
      from: 'My review comments on your changes:',
    );
    Future<void> show(String message) => tester.pumpWidget(
      themed(
        Align(
          alignment: Alignment.topRight,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: UserMessageText(message),
            ),
          ),
        ),
      ),
    );
    final rule = find.byKey(const ValueKey('replies-end'));
    await show(withReplies([card], 'Is there anything you would change?'));
    expect(rule, findsOneWidget);
    expect(find.textContaining('end of replies'), findsNothing);
    final comment = tester.getRect(find.text('Should this be tracerClient?'));
    final typed = tester.getRect(
      find.text('Is there anything you would change?'),
    );
    final at = tester.getRect(rule);
    expect(at.top, greaterThan(comment.bottom));
    expect(at.bottom, lessThan(typed.top));
    await render(tester, find.byType(UserMessageText), 'replies_end_rule');
    // Cards alone, or text alone: nothing to part.
    await show(withReplies([card], ''));
    expect(rule, findsNothing);
    await show('Just text.');
    expect(rule, findsNothing);
  });
}
