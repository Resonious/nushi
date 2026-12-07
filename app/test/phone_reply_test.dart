// Replying on the phone: text selected by touch gets one menu, the
// selection's own, with Copy and Reply (iOS's menu hid Nushi's toolbar
// over the selection); Reply opens the reply box, which stays above the
// keyboard. A mouse still gets Nushi's toolbar. On touch the box stays
// through a scroll, and through a tap once something is typed in it.

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/composer/reply_cards.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/phone/keyboard.dart';
import 'package:nushi/phone/phone.dart';
import 'package:nushi/phone/platform.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'long_chat.dart';

final Chat _chat = chat('a', 'claude', 'Fix the flaky relay test');

const _answer =
    'The relay drops the socket when the phone sleeps, so the test waits '
    'for a reconnect that the fake clock never brings.';

/// The phone app on a [size] screen, in the chat, [before] ahead of its
/// question and answer.
Future<(Phone, PhonePlatform)> _chatOpen(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  List<Item> before = const [],
}) async {
  final fake = FakeDaemon([_chat])
    ..answer = (input) => input is GetChatRequest
        ? GetChatResponse(
            chat: _chat,
            items: [
              ...before,
              Item(
                id: 'u1',
                kind: ItemKind.ITEM_KIND_USER_MESSAGE,
                text: _question,
              ),
              Item(
                id: 'm1',
                kind: ItemKind.ITEM_KIND_AGENT_MESSAGE,
                text: _answer,
              ),
            ],
          )
        : null;
  final phone = await startPhone(
    tester,
    fake,
    size: size,
    ratio: 3,
    still: true,
  );
  await tester.tap(find.text('Fix the flaky relay test'));
  await tester.pumpAndSettle();
  return (phone, phone.platform);
}

const _question = 'Why is the relay test flaky?';

/// The middle of [word] in the agent's answer, or in the paragraph that
/// has [inside]. The question is above the answer, so clear of a reply box
/// on it, which opens below when there is no room above.
Offset _at(WidgetTester tester, String word, [String inside = 'fake clock']) {
  final para = tester.renderObject<RenderParagraph>(
    find.textContaining(inside, findRichText: true).last,
  );
  final i = para.text.toPlainText().indexOf(word);
  final box = para
      .getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + word.length),
      )
      .first
      .toRect();
  return para.localToGlobal(box.center);
}

/// A long press on [word] (in the paragraph with [inside]), as a finger
/// selects it.
Future<void> _longPress(
  WidgetTester tester,
  String word, [
  String inside = 'fake clock',
]) async {
  final touch = await tester.startGesture(_at(tester, word, inside));
  await tester.pump(const Duration(milliseconds: 600));
  await touch.up();
  await tester.pumpAndSettle();
}

/// Earlier turns, enough to scroll the phone's transcript.
final List<Item> _earlier = longChat('old', turns: 2);

/// The open reply box's text.
String _replyText(WidgetTester tester) => tester
    .widget<TextField>(
      find.descendant(
        of: find.byType(ReplyBox),
        matching: find.byType(TextField),
      ),
    )
    .controller!
    .text;

/// A long press on [word], then Reply: the reply box opens on it.
Future<void> _replyTo(WidgetTester tester, String word) async {
  await _longPress(tester, word);
  await tester.tap(find.text('Reply'));
  await tester.pumpAndSettle();
  expect(tester.widget<ReplyBox>(find.byType(ReplyBox)).quote, word);
}

/// A finger's drag down the transcript from [word]'s place, past the
/// touch slop, a step a frame.
Future<void> _scroll(WidgetTester tester, String word) async {
  final finger = await tester.startGesture(_at(tester, word));
  for (var i = 0; i < 8; i++) {
    await finger.moveBy(const Offset(0, 30));
    await tester.pump();
  }
  await finger.up();
  await tester.pumpAndSettle();
}

void main() {
  // The app's fonts: the test font's tall lines overflow a reply's card.
  setUpAll(loadFonts);

  // Each phone's screen and the keyboard's height over it (with its form
  // bar); landscape leaves a strip.
  for (final (size, keyboard) in [
    (const Size(390, 844), 336.0),
    (const Size(430, 932), 346.0),
    (const Size(844, 390), 240.0),
  ]) {
    testWidgets('${size.width.round()}x${size.height.round()}: a long press '
        'selects a word, its menu has Copy and Reply, and Reply opens the box '
        'with the word, above the keyboard', (tester) async {
      final (phone, platform) = await _chatOpen(tester, size: size);
      await _longPress(tester, 'socket');

      // One menu, the platform's, over the selection; no toolbar of Nushi's.
      expect(find.byType(CupertinoTextSelectionToolbar), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Reply'), findsOneWidget);
      expect(find.text('Select All'), findsNothing);
      expect(find.byType(SelectionToolbar), findsNothing);

      await tester.tap(find.text('Reply'));
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoTextSelectionToolbar), findsNothing);
      final box = find.byType(ReplyBox);
      expect(tester.widget<ReplyBox>(box).quote, 'socket');
      final r = tester.getRect(box);
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(size.width));

      // The keyboard comes up (and its form bar): the box and its send
      // button stay above it.
      final field = find.descendant(of: box, matching: find.byType(TextField));
      await tester.tap(field);
      await tester.pump();
      final top = size.height - keyboard;
      platform.keyboard.value = keyboardInset(
        appBottom: size.height,
        viewportTop: 0,
        viewportHeight: top,
      );
      await tester.pumpAndSettle();
      final send = find.byTooltip('Add to the message\u2002⏎');
      expect(tester.getRect(box).bottom, lessThanOrEqualTo(top));
      expect(tester.getRect(box).top, greaterThanOrEqualTo(0));
      expect(tester.getRect(send).bottom, lessThanOrEqualTo(top));

      await tester.enterText(field, 'Can the fake clock bring it?');
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(find.byType(ReplyBox), findsNothing);
      final cards = tester.widget<ReplyCards>(find.byType(ReplyCards));
      expect(cards.replies.value, [
        (quote: 'socket', text: 'Can the fake clock bring it?', from: ''),
      ]);
      expect(tester.takeException(), isNull);
      await endPhone(tester, phone);
    }, variant: onPhone);
  }

  testWidgets('Copy puts the selection on the clipboard', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final (phone, _) = await _chatOpen(tester);
    await _longPress(tester, 'reconnect');
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(copied, 'reconnect');
    expect(find.byType(ReplyBox), findsNothing);
    await endPhone(tester, phone);
  }, variant: onPhone);

  testWidgets('Android: the same menu, Material', (tester) async {
    final (phone, _) = await _chatOpen(tester);
    await _longPress(tester, 'socket');
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Reply'), findsOneWidget);
    expect(find.byType(SelectionToolbar), findsNothing);
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(tester.widget<ReplyBox>(find.byType(ReplyBox)).quote, 'socket');
    await endPhone(tester, phone);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a mouse gets the toolbar where it went up, no menu', (
    tester,
  ) async {
    final (phone, _) = await _chatOpen(tester, size: const Size(900, 700));
    final drag = await tester.startGesture(
      _at(tester, 'relay'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await drag.moveTo(_at(tester, 'socket'));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byType(SelectionToolbar), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsOneWidget);
    await endPhone(tester, phone);
  }, variant: onMac);

  testWidgets('a finger scrolling the transcript leaves the reply box open, '
      'empty or typed in', (tester) async {
    final (phone, _) = await _chatOpen(tester, before: _earlier);
    await _replyTo(tester, 'socket');

    final y = _at(tester, 'socket').dy;
    await _scroll(tester, 'drops');
    expect(_at(tester, 'socket').dy, greaterThan(y), reason: 'it scrolled');
    expect(tester.widget<ReplyBox>(find.byType(ReplyBox)).quote, 'socket');

    await tester.enterText(
      find.descendant(
        of: find.byType(ReplyBox),
        matching: find.byType(TextField),
      ),
      'Does the phone sleep in the test?',
    );
    await _scroll(tester, 'drops');
    expect(tester.widget<ReplyBox>(find.byType(ReplyBox)).quote, 'socket');
    expect(_replyText(tester), 'Does the phone sleep in the test?');
    expect(tester.takeException(), isNull);
    await endPhone(tester, phone);
  }, variant: onPhone);

  testWidgets('a tap on the transcript closes an empty reply box; one with '
      'text stays until the text is deleted or it is sent', (tester) async {
    final (phone, _) = await _chatOpen(tester);
    await _replyTo(tester, 'socket');
    final field = find.descendant(
      of: find.byType(ReplyBox),
      matching: find.byType(TextField),
    );

    // The box's own touches aren't taps on the transcript.
    await tester.tap(
      find.descendant(
        of: find.byType(ReplyBox),
        matching: find.byType(QuoteBlock),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsOneWidget);

    await tester.enterText(field, 'Is the clock ever moved?');
    await tester.tapAt(_at(tester, 'flaky', _question));
    await tester.pumpAndSettle();
    expect(tester.widget<ReplyBox>(find.byType(ReplyBox)).quote, 'socket');
    expect(_replyText(tester), 'Is the clock ever moved?');

    // Only spaces left: as good as empty.
    await tester.enterText(field, '  ');
    await tester.tapAt(_at(tester, 'flaky', _question));
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsNothing);

    // Typed in again, it goes with a send.
    await _replyTo(tester, 'reconnect');
    await tester.enterText(field, 'Where is it waited for?');
    await tester.tap(find.byTooltip('Add to the message ⏎'));
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsNothing);
    expect(tester.widget<ReplyCards>(find.byType(ReplyCards)).replies.value, [
      (quote: 'reconnect', text: 'Where is it waited for?', from: ''),
    ]);
    await endPhone(tester, phone);
  }, variant: onPhone);

  testWidgets('two fingers or a cancelled touch are no tap: an empty box '
      'stays', (tester) async {
    final (phone, _) = await _chatOpen(tester);
    await _replyTo(tester, 'socket');

    final one = await tester.startGesture(_at(tester, 'flaky', _question));
    final two = await tester.startGesture(_at(tester, 'Why', _question));
    await tester.pump();
    await one.up();
    await two.up();
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsOneWidget);

    final cancelled = await tester.startGesture(
      _at(tester, 'flaky', _question),
    );
    await tester.pump();
    await cancelled.cancel();
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsOneWidget);

    // A finger that went past the slop and came back scrolled: no tap.
    final back = await tester.startGesture(_at(tester, 'flaky', _question));
    await back.moveBy(const Offset(0, kTouchSlop + 10));
    await tester.pump();
    await back.moveBy(const Offset(0, -kTouchSlop - 10));
    await tester.pump();
    await back.up();
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsOneWidget);
    await endPhone(tester, phone);
  }, variant: onPhone);

  testWidgets('a long press under a box with text selects anew and keeps the '
      "box's quote; its menu offers no second Reply", (tester) async {
    final (phone, _) = await _chatOpen(tester);
    await _replyTo(tester, 'socket');
    await tester.enterText(
      find.descendant(
        of: find.byType(ReplyBox),
        matching: find.byType(TextField),
      ),
      'Why does it sleep?',
    );
    await _longPress(tester, 'relay', _question);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Reply'), findsNothing);
    expect(find.text('Select All'), findsNothing);
    expect(tester.widget<ReplyBox>(find.byType(ReplyBox)).quote, 'socket');
    expect(_replyText(tester), 'Why does it sleep?');

    await tester.tap(find.byTooltip('Add to the message ⏎'));
    await tester.pumpAndSettle();
    expect(tester.widget<ReplyCards>(find.byType(ReplyCards)).replies.value, [
      (quote: 'socket', text: 'Why does it sleep?', from: ''),
    ]);
    await endPhone(tester, phone);
  }, variant: onPhone);

  testWidgets('a long press under an empty box closes it, and the new '
      "selection's menu offers Reply", (tester) async {
    final (phone, _) = await _chatOpen(tester);
    await _replyTo(tester, 'socket');
    await _longPress(tester, 'relay', _question);
    expect(find.byType(ReplyBox), findsNothing);
    expect(find.text('Copy'), findsOneWidget);
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(tester.widget<ReplyBox>(find.byType(ReplyBox)).quote, 'relay');

    // Held, then dragged past the slop to grow the selection: the same.
    final hold = await tester.startGesture(_at(tester, 'flaky', _question));
    await tester.pump(const Duration(milliseconds: 600));
    await hold.moveBy(const Offset(kTouchSlop + 10, 0));
    await tester.pump();
    await hold.up();
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsNothing);
    expect(find.text('Reply'), findsOneWidget);
    await endPhone(tester, phone);
  }, variant: onPhone);

  testWidgets('a mouse press on the transcript still closes the box at once, '
      'text and all', (tester) async {
    final (phone, _) = await _chatOpen(tester, size: const Size(900, 700));
    final drag = await tester.startGesture(
      _at(tester, 'relay'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await drag.moveTo(_at(tester, 'socket'));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(ReplyBox),
        matching: find.byType(TextField),
      ),
      'Is this kept?',
    );
    final press = await tester.startGesture(
      _at(tester, 'flaky', _question),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(find.byType(ReplyBox), findsNothing);
    await press.up();
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsNothing);
    await endPhone(tester, phone);
  }, variant: onMac);
}
