import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/text/clock.dart';
import 'package:nushi/transcript/turn_status.dart';

import 'harness.dart';

// The status line's time is the turn's time worked as the daemon counts
// it (API 160): your waits on a prompt or a question aren't in it, so it
// doesn't jump as you answer, and "Done in" leaves them out too. A daemon
// that doesn't count it is read as before, from the turn's start.

Widget _app(ChatState chat) => themed(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 520, child: TurnStatus(chat)),
  ),
);

ChatState _chat() => ChatState('c', '/x')
  ..loaded = true
  ..items.addAll([
    Item(id: 'u', kind: ItemKind.ITEM_KIND_USER_MESSAGE, text: 'Go'),
    Item(id: 'a', kind: ItemKind.ITEM_KIND_AGENT_MESSAGE, text: 'On it.'),
  ]);

/// The line's next tick, as it repaints on the one [secondClock], and what
/// changed with it settled ("Waiting for you" crossfading in or out).
Future<void> _tick(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

void main() {
  late DateTime now;
  setUp(() {
    now = fixtureNow;
    clock = () => now;
  });

  /// Moves the app's clock on by [d].
  void pass(Duration d) => now = now.add(d);

  /// Unix milliseconds of the app's clock now, as the daemon sends a time.
  Int64 ms() => Int64(now.millisecondsSinceEpoch);

  testWidgets('the time stops while a prompt waits and goes on from there '
      'once it is answered: it never jumps by the wait', (tester) async {
    final chat = _chat();
    final started = ms();
    ChatStatus status({required int worked, bool waiting = false}) =>
        ChatStatus(
          busy: true,
          started: started,
          waiting: waiting,
          worked: Int64(worked),
          workingSince: waiting ? Int64.ZERO : ms(),
        );
    chat.status(status(worked: 0));
    await tester.pumpWidget(_app(chat));
    pass(const Duration(seconds: 10));
    await _tick(tester);
    expect(find.text('10s'), findsOneWidget);

    // A permission prompt: the daemon stops the clock at 10s.
    chat.status(status(worked: 10000, waiting: true));
    await _tick(tester);
    expect(find.text('Waiting for you'), findsOneWidget);
    expect(find.text('10s'), findsNothing);

    // Answered ten minutes later: on from 10s, not from 10m 10s.
    pass(const Duration(minutes: 10));
    chat.status(status(worked: 10000));
    await _tick(tester);
    expect(find.text('10s'), findsOneWidget);
    pass(const Duration(seconds: 5));
    await _tick(tester);
    expect(find.text('15s'), findsOneWidget);
    expect(find.textContaining('10m'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('"Done in" is the time the turn worked, the wait left out', (
    tester,
  ) async {
    final chat = _chat();
    final started = ms();
    chat.status(
      ChatStatus(
        busy: true,
        started: started,
        worked: Int64.ZERO,
        workingSince: ms(),
      ),
    );
    await tester.pumpWidget(_app(chat));
    pass(const Duration(minutes: 10, seconds: 30));
    chat
      ..status(ChatStatus(ended: TurnEnd.TURN_END_DONE, worked: Int64(30000)))
      ..notifyListeners();
    expect(chat.lastTurn, const Duration(seconds: 30));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Done in 30s'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("an older daemon's status, with no time worked, counts from "
      'the start as before, the wait in it', (tester) async {
    final chat = _chat();
    final started = ms();
    chat.status(ChatStatus(busy: true, started: started));
    expect(chat.worked, isNull);
    await tester.pumpWidget(_app(chat));
    pass(const Duration(seconds: 10));
    chat.status(ChatStatus(busy: true, started: started, waiting: true));
    await _tick(tester);
    expect(find.text('Waiting for you'), findsOneWidget);
    pass(const Duration(minutes: 10));
    chat.status(ChatStatus(busy: true, started: started));
    await _tick(tester);
    expect(find.text('10m 10s'), findsOneWidget);
    pass(const Duration(seconds: 20));
    chat
      ..status(ChatStatus(ended: TurnEnd.TURN_END_DONE))
      ..notifyListeners();
    expect(chat.lastTurn, const Duration(minutes: 10, seconds: 30));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Done in 10m 30s'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });

  test('a start the app reads after its own clock (a phone a little behind '
      'the Mac) never counts below what the turn worked', () {
    final chat = _chat()
      ..status(
        ChatStatus(
          busy: true,
          started: msAgo(const Duration(minutes: 1)),
          worked: Int64(20000),
          workingSince: Int64(
            fixtureNow.add(const Duration(seconds: 3)).millisecondsSinceEpoch,
          ),
        ),
      );
    expect(chat.turnWorked, const Duration(seconds: 20));
  });
}
