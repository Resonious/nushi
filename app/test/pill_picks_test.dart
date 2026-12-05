import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/composer/config_picks.dart';
import 'package:nushi/composer/pickers.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/motion.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';

// The mode, model and effort pills show a pick at once (ADR 0153):
// SetConfigOption answers nothing, so the pill holds the pick from the
// press until its call returns and then until the daemon's value moves or
// Waits.handover has passed, then the daemon's value shows; a failure
// puts back the old value with the failure toast; of two quick picks the
// later shows.

ConfigOption _mode(String current) => ConfigOption(
  id: 'mode',
  category: 'mode',
  name: 'Mode',
  current: current,
  values: [
    for (final (v, n) in [('ask', 'Ask'), ('plan', 'Plan'), ('auto', 'Auto')])
      ConfigValue(value: v, name: n),
  ],
);

/// The pills over options the daemon says (its value [daemon] holds),
/// each pick's call one of [calls], answered when the test says.
class _Pills {
  new(this.daemon);

  String daemon;
  final calls = <(String, Completer<void>)>[];
  late final picks = ConfigPicks(() => [_mode(daemon)]);

  Widget get view => themed(
    Center(
      child: Pickers(
        options: [_mode(daemon)],
        picks: picks,
        onPick: (id, value) {
          final c = Completer<void>();
          calls.add((value, c));
          return c.future;
        },
      ),
    ),
  );
}

Future<void> _pick(WidgetTester tester, String from, String to) async {
  await tester.tap(find.text(from));
  await tester.pumpAndSettle();
  await tester.tap(find.text(to).last);
  await tester.pump();
  await tester.pump();
}

/// The pill's label: its value's name.
Finder _pill(String name) => find.text(name);

void main() {
  setUpAll(loadFonts);

  testWidgets('a pick shows at once; the event after the answer keeps it, '
      'with no flash of the old value', (tester) async {
    final p = _Pills('ask');
    await tester.pumpWidget(p.view);
    await _pick(tester, 'Ask', 'Plan');
    expect(_pill('Plan'), findsOne);
    expect(_pill('Ask'), findsNothing);
    // The call returns; the daemon's event comes a moment after it.
    p.calls.single.$2.complete();
    await tester.pump();
    expect(_pill('Plan'), findsOne);
    await tester.pump(Waits.handover ~/ 2);
    expect(_pill('Plan'), findsOne);
    p.daemon = 'plan';
    await tester.pumpWidget(p.view);
    expect(_pill('Plan'), findsOne);
    await tester.pump(Waits.handover);
    expect(_pill('Plan'), findsOne);
    // Changed elsewhere later (the terminal): the daemon wins.
    p.daemon = 'auto';
    await tester.pumpWidget(p.view);
    expect(_pill('Auto'), findsOne);
  });

  testWidgets('an agent that takes the call but sends no event: its value '
      'is back once Waits.handover has passed', (tester) async {
    final p = _Pills('ask');
    await tester.pumpWidget(p.view);
    await _pick(tester, 'Ask', 'Plan');
    p.calls.single.$2.complete();
    await tester.pump();
    await tester.pump(Waits.handover - const Duration(milliseconds: 1));
    expect(_pill('Plan'), findsOne);
    await tester.pump(const Duration(milliseconds: 1));
    expect(_pill('Ask'), findsOne);
    expect(_pill('Plan'), findsNothing);
  });

  testWidgets('the event before the answer: the pick throughout, then the '
      "daemon's same value", (tester) async {
    final p = _Pills('ask');
    await tester.pumpWidget(p.view);
    await _pick(tester, 'Ask', 'Plan');
    p.daemon = 'plan';
    await tester.pumpWidget(p.view);
    expect(_pill('Plan'), findsOne);
    p.calls.single.$2.complete();
    await tester.pump();
    expect(_pill('Plan'), findsOne);
    await tester.pump(Waits.handover);
    expect(_pill('Plan'), findsOne);
    expect(_pill('Ask'), findsNothing);
  });

  testWidgets("a chat's picks end with it: no wait left behind", (
    tester,
  ) async {
    final chat = ChatState('c', '/Users/me/ferns')..config = [_mode('ask')];
    final picks = ConfigPicks.of(chat);
    expect(ConfigPicks.of(chat), same(picks));
    await picks.pick('mode', 'plan', () async {});
    expect(picks.shown(chat.config).single.current, 'plan');
    // Its call returned: it waits Waits.handover for the daemon, a wait
    // the chat's end cancels (a pending timer would fail this test).
    chat.dispose();
    await tester.pump(Waits.handover);
  });

  testWidgets('a pick that fails puts the old value back and says why', (
    tester,
  ) async {
    final p = _Pills('ask');
    await tester.pumpWidget(p.view);
    await _pick(tester, 'Ask', 'Auto');
    expect(_pill('Auto'), findsOne);
    p.calls.single.$2.completeError(StateError('the agent refused the mode'));
    await tester.pump();
    await tester.pump(Motion.enter);
    expect(_pill('Ask'), findsOne);
    expect(_pill('Auto'), findsNothing);
    expect(find.textContaining('the agent refused the mode'), findsOne);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testWidgets("of two quick picks the later shows; the earlier's return "
      'or failure leaves it', (tester) async {
    final p = _Pills('ask');
    await tester.pumpWidget(p.view);
    await _pick(tester, 'Ask', 'Plan');
    await _pick(tester, 'Plan', 'Auto');
    expect(_pill('Auto'), findsOne);
    expect(p.calls.map((c) => c.$1), ['plan', 'auto']);
    p.calls.first.$2.complete();
    await tester.pump();
    expect(_pill('Auto'), findsOne);
    p.calls.last.$2.complete();
    await tester.pump();
    expect(_pill('Auto'), findsOne);
    await tester.pump(Waits.handover);

    // An earlier pick that fails while a later one is asked.
    final q = _Pills('ask');
    await tester.pumpWidget(Container());
    await tester.pumpWidget(q.view);
    await _pick(tester, 'Ask', 'Plan');
    await _pick(tester, 'Plan', 'Auto');
    q.calls.first.$2.completeError(StateError('too soon'));
    await tester.pump();
    expect(_pill('Auto'), findsOne);
    q.calls.last.$2.complete();
    await tester.pump();
    expect(_pill('Auto'), findsOne);
    // Both returned, no event: the daemon's value once the wait is over.
    await tester.pump(Waits.handover);
    expect(_pill('Ask'), findsOne);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });
}
