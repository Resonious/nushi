import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/text/clock.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// Stop shows stopping at once (ADR 0153): from the press until the turn
// has ended, so it never flips back to Stop while the turn winds down; a
// cancel that fails puts Stop back and says why.

final _running = ChatStatus(
  busy: true,
  started: Int64(clock().millisecondsSinceEpoch),
);

/// The app on chat c, its turn running; CancelTurn answers [cancel].
Future<(Daemon, FakeDaemon)> _app(
  WidgetTester tester, {
  required Object? Function() cancel,
}) async {
  final c = chat('c', 'claude', 'Tidy the greenhouse notes');
  final fake = FakeDaemon([c])
    ..answer = (input) => switch (input) {
      GetChatRequest(chatId: 'c') => GetChatResponse(chat: c, status: _running),
      CancelTurnRequest() => cancel(),
      _ => null,
    };
  final d = await openApp(tester, fake, size: const Size(1400, 800));
  fake.emit(EventsResponse(chatId: 'c', seq: Int64(9), status: _running));
  await tester.pump();
  return (d, fake);
}

Finder get _stop => find.byTooltip(withKey('Stop', 'Esc'));
Finder get _stoppingNow => find.byTooltip('Stopping…');

int _cancels(FakeDaemon f) => f.calls.whereType<CancelTurnRequest>().length;

void main() {
  setUpAll(loadFonts);

  testWidgets('Stop shows stopping at once, and until the turn has ended, '
      'not only while the cancel is asked', (tester) async {
    final (d, fake) = await _app(tester, cancel: CancelTurnResponse.new);
    await tester.tap(_stop);
    await tester.pump();
    expect(_stoppingNow, findsOne);
    expect(_stop, findsNothing);
    // The cancel answered; the turn still winds down.
    await tester.pump(Waits.slow);
    expect(_cancels(fake), 1);
    expect(_stoppingNow, findsOne);
    expect(d.chats['c']!.stopping, isTrue);
    fake.emit(
      EventsResponse(chatId: 'c', seq: Int64(10), status: ChatStatus()),
    );
    await tester.pump();
    expect(d.chats['c']!.stopping, isFalse);
    await tester.pumpAndSettle();
    expect(_stoppingNow, findsNothing);
    expect(_stop, findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a cancel that fails puts Stop back and says why', (
    tester,
  ) async {
    final (d, _) = await _app(
      tester,
      cancel: () => throw ConnectException(Code.unavailable, 'the agent hung'),
    );
    await tester.tap(_stop);
    await tester.pump();
    await tester.pump(Motion.enter);
    expect(_stop, findsOne);
    expect(_stoppingNow, findsNothing);
    expect(find.textContaining('the agent hung'), findsOne);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Esc and Stop again while the cancel is asked send one; '
      'once it answered, Stop asks again', (tester) async {
    var held = Completer<CancelTurnResponse>();
    final (d, fake) = await _app(tester, cancel: () => held.future);
    await tester.tap(_stop);
    await tester.pump();
    await tester.tap(_stoppingNow);
    await tester.tap(find.byType(TextField));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    held.complete(CancelTurnResponse());
    await tester.pump();
    expect(_cancels(fake), 1);
    held = Completer<CancelTurnResponse>()..complete(CancelTurnResponse());
    await tester.tap(_stoppingNow);
    await tester.pump();
    expect(_cancels(fake), 2);
    expect(_stoppingNow, findsOne);
    await closeView(tester, d);
  }, variant: onMac);
}
