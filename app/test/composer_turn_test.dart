import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chat.dart';
import 'package:nushi/clock.dart';
import 'package:nushi/composer.dart';
import 'package:nushi/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// UX review, finding 16: while a turn runs, the Mac's box has Queue and
// Stop and send as buttons too (they were ⏎ and ⌘⏎ only), and a queued message
// can be sent now.

/// A box for a chat whose turn runs, with one message queued.
/// With [sendFails], the daemon refuses every send.
Future<(FakeDaemon, Daemon, ChatState)> _box(
  WidgetTester tester, {
  bool sendFails = false,
  Future<UnqueueResponse>? unqueue,
}) async {
  final fake = FakeDaemon([])
    ..answer = (input) => switch (input) {
      UnqueueRequest() when unqueue != null => unqueue,
      UnqueueRequest() => UnqueueResponse(
        message: QueuedMessage(id: 'q1', text: 'Then docs'),
      ),
      SendPromptRequest() when sendFails => throw ConnectException(
        Code.internal,
        'the agent is gone',
      ),
      _ => null,
    };
  final d = await fake.connect(tester);
  final chat = ChatState('c', '/Users/me/nushi')
    ..agent = 'claude'
    ..loaded = true
    ..busy = true
    ..started = clock()
    ..queue = [QueuedMessage(id: 'q1', text: 'Then docs')];
  d.chats['c'] = chat;
  await tester.pumpWidget(
    themed(
      Align(
        alignment: Alignment.bottomCenter,
        child: RepaintBoundary(
          key: const Key('box'),
          child: Container(
            width: 640,
            color: Tokens.dark.base,
            child: Padding(
              padding: const EdgeInsets.all(12),
              // As the chat's view, which builds it again as it changes.
              child: ListenableBuilder(
                listenable: chat,
                builder: (context, _) => Composer(chat: chat, daemon: d),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return (fake, d, chat);
}

void main() {
  setUpAll(loadFonts);

  testWidgets(
    'written while a turn runs: Queue and Stop and send beside Stop',
    (tester) async {
      final (fake, d, _) = await _box(tester);
      expect(find.byTooltip('Queue\u2002⏎'), findsNothing); // nothing written
      await tester.enterText(find.byType(TextField), 'Also the README');
      await tester.pump();
      expect(find.byTooltip('Queue\u2002⏎'), findsOne);
      expect(find.byTooltip('Stop and send\u2002⌘⏎'), findsOne);
      expect(find.byTooltip('Stop\u2002Esc'), findsOne);
      await tester.pump(Motion.quick); // the buttons popped in
      await expectLater(
        find.byKey(const Key('box')),
        matchesGoldenFile('goldens/composer_turn_dark.png'),
      );
      await tester.tap(find.byTooltip('Stop and send\u2002⌘⏎'));
      await tester.pump();
      final sent = fake.calls.whereType<SendPromptRequest>().single;
      expect((sent.text, sent.now), ('Also the README', true));
      await tester.enterText(find.byType(TextField), 'And the tests');
      await tester.pump();
      await tester.tap(find.byTooltip('Queue\u2002⏎'));
      await tester.pump();
      final queued = fake.calls.whereType<SendPromptRequest>().last;
      expect(
        (queued.text, queued.queue, queued.now),
        ('And the tests', true, false),
      );
      d.dispose();
    },
    variant: onMac,
  );

  testWidgets('a queued message sent now: one call, the daemon sending it '
      'in place of the turn', (tester) async {
    final (fake, d, chat) = await _box(tester);
    await tester.enterText(find.byType(TextField), 'Also the README');
    await tester.tap(find.byTooltip('Send now: stop the turn and send it'));
    await tester.pumpAndSettle();
    final r = fake.calls.whereType<UnqueueRequest>().single;
    expect((r.id, r.sendNow), ('q1', true));
    expect(fake.calls.whereType<SendPromptRequest>(), isEmpty);
    expect(chat.draft.text.text, 'Also the README'); // the box is left
    d.dispose();
  }, variant: onMac);

  testWidgets("a queued message's × pressed twice while it's taken back "
      'asks once (ADR 0153)', (tester) async {
    final held = Completer<UnqueueResponse>();
    final (fake, d, _) = await _box(tester, unqueue: held.future);
    await tester.tap(find.byTooltip('Remove'));
    await tester.pump();
    await tester.tap(find.byTooltip('Remove'));
    await tester.pump();
    held.complete(UnqueueResponse(message: QueuedMessage(id: 'q1')));
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<UnqueueRequest>(), hasLength(1));
    d.dispose();
  }, variant: onMac);

  testWidgets('a queued message sent now by a daemon before sendNowApi: out '
      'of the queue, then in place of the turn', (tester) async {
    final (fake, d, chat) = await _box(tester);
    d.daemonApi = sendNowApi - 1;
    await tester.tap(find.byTooltip('Send now: stop the turn and send it'));
    await tester.pump();
    expect(fake.calls.whereType<UnqueueRequest>().single.id, 'q1');
    final sent = fake.calls.whereType<SendPromptRequest>().single;
    expect((sent.text, sent.now), ('Then docs', true));
    // No turn: nothing to send it in place of.
    chat.apply(EventsResponse(seq: Int64(1), status: ChatStatus()));
    await tester.pump();
    expect(find.byTooltip('Send now: stop the turn and send it'), findsNothing);
    d.dispose();
  }, variant: onMac);

  testWidgets('a queued message sent now that fails to send is back in the '
      'box, after what was written, by a daemon before sendNowApi', (
    tester,
  ) async {
    final (fake, d, chat) = await _box(tester, sendFails: true);
    d.daemonApi = sendNowApi - 1;
    await tester.enterText(find.byType(TextField), 'Also the README');
    await tester.tap(find.byTooltip('Send now: stop the turn and send it'));
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<UnqueueRequest>().single.id, 'q1');
    expect(chat.draft.text.text, 'Also the README\n\nThen docs');
    expect(find.textContaining('the agent is gone'), findsOne);
    d.dispose();
  }, variant: onMac);
}
