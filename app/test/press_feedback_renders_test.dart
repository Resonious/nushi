import 'dart:async';

import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/composer.dart' show Composer;
import 'package:nushi/controls/widgets.dart' show withKey;
import 'package:nushi/daemon/daemon.dart' show Daemon;
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/phone/phone_app.dart';
import 'package:nushi/phone/platform.dart';
import 'package:nushi/text/clock.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// Pictures of what a press shows (ADR 0153), to look at: a
// menu pick's spinner toast, Stop stopping, a pill mid-pick and the
// phone's sheet. Only drawn (make renders); they use nothing but the
// fake and taps, so they draw the same moment before and after a change.

final _running = ChatStatus(
  busy: true,
  started: Int64(clock().millisecondsSinceEpoch),
);

ConfigOption _mode(String current) => ConfigOption(
  id: 'mode',
  category: 'mode',
  name: 'Mode',
  current: current,
  values: [
    ConfigValue(value: 'ask', name: 'Ask before edits'),
    ConfigValue(value: 'plan', name: 'Plan mode'),
    ConfigValue(value: 'auto', name: 'Edit automatically'),
  ],
);

/// The Mac's window on chat c ([status]), its other answers [more]'s.
Future<Daemon> _mac(
  WidgetTester tester,
  ChatStatus status,
  Brightness b,
  double width, {
  Object? Function(Object input)? more,
  List<ConfigOption> config = const [],
}) async {
  final c = chat('c', 'claude', 'Re-pot the ferns', status: status);
  final fake = FakeDaemon([c])
    ..answer = (input) =>
        more?.call(input) ??
        switch (input) {
          GetChatRequest(chatId: 'c') => GetChatResponse(
            chat: c,
            status: status,
            config: config,
          ),
          _ => null,
        };
  final d = await openApp(tester, fake, size: Size(width, 900), brightness: b);
  fake.emit(EventsResponse(chatId: 'c', seq: Int64(9), status: status));
  await tester.pumpAndSettle();
  return d;
}

void main() {
  setUpAll(loadFonts);
  rendersOnly();

  for (final b in Brightness.values) {
    for (final w in [1700.0, 720.0]) {
      final at = '${b.name}_${w.toInt()}';

      renderTest('a menu pick that takes a while, $at', (tester) async {
        final held = Completer<SleepChatResponse>();
        final d = await _mac(
          tester,
          ChatStatus(canSleep: true),
          b,
          w,
          more: (input) => input is SleepChatRequest ? held.future : null,
        );
        await tester.tap(find.byTooltip('Chat menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sleep').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 300)); // its slide in
        await render(tester, find.byType(NushiApp), 'menu_pick_$at');
        held.complete(SleepChatResponse());
        await tester.pumpAndSettle(const Duration(seconds: 10));
        await closeView(tester, d);
      }, variant: onMac);

      renderTest('Stop pressed, the turn winding down, $at', (tester) async {
        final d = await _mac(
          tester,
          _running,
          b,
          w,
          more: (input) =>
              input is CancelTurnRequest ? CancelTurnResponse() : null,
        );
        // The box alone, at rest and stopping, to look at Stop at its size.
        await render(tester, find.byType(Composer), 'stop_box_rest_$at');
        await tester.tap(find.byTooltip(withKey('Stop', 'Esc')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        await render(tester, find.byType(NushiApp), 'stop_$at');
        await render(tester, find.byType(Composer), 'stop_box_$at');
        await tester.pumpAndSettle(const Duration(seconds: 10));
        await closeView(tester, d);
      }, variant: onMac);

      renderTest('a mode picked, its call not back, $at', (tester) async {
        final held = Completer<SetConfigOptionResponse>();
        final d = await _mac(
          tester,
          ChatStatus(),
          b,
          w,
          config: [_mode('ask')],
          more: (input) => input is SetConfigOptionRequest ? held.future : null,
        );
        await tester.tap(find.text('Ask before edits'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Plan mode').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        await render(tester, find.byType(NushiApp), 'pill_$at');
        held.complete(SetConfigOptionResponse());
        await tester.pumpAndSettle(const Duration(seconds: 10));
        await closeView(tester, d);
      }, variant: onMac);
    }

    renderTest("the phone's Archive, a question to ask, ${b.name}", (
      tester,
    ) async {
      viewport(tester, const Size(390, 844), ratio: 2, brightness: b);
      final c = chat('a', 'claude', 'Re-pot the ferns', status: ChatStatus());
      final fake = FakeDaemon([c])
        ..answer = (input) => switch (input) {
          GetChatRequest() => GetChatResponse(chat: c, status: c.status),
          ListTerminalsRequest() => ListTerminalsResponse(
            terminals: [Terminal(id: 't', program: 'npm run dev')],
          ),
          _ => null,
        };
      final phone = await startPhone(
        tester,
        fake,
        platform: PhonePlatform()..saved = pairedRecord(),
      );
      await tester.tap(find.text('Re-pot the ferns'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Chat'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      await render(tester, find.byType(PhoneApp), 'phone_sheet_${b.name}');
      await endPhone(tester, phone);
    });
  }
}
