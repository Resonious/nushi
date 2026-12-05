import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/agents/trust_ask.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/daemon/daemon.dart' show DaemonStart;
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/motion/spinner.dart';
import 'package:nushi/phone/chat_sheet.dart';
import 'package:nushi/phone/phone.dart';
import 'package:nushi/phone/platform.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// The phone's chat sheet shows each press at once (ADR 0153): Pin, Sleep
// and Archive close it first, the chat's screen asking their questions;
// Wake is busy until it's done. A move the phone has no trust card for
// ends saying so, and Notifications' switch shows a flip at once.

/// The phone on one chat, [status] its state, its sheet open; the
/// daemon's other answers [more]'s.
Future<(Phone, FakeDaemon)> _sheet(
  WidgetTester tester, {
  required ChatStatus status,
  Object? Function(Object input)? more,
}) async {
  viewport(tester, const Size(390, 760), ratio: 2);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final c = chat('a', 'claude', 'Re-pot the ferns', status: status);
  final fake = FakeDaemon([c])
    ..answer = (input) =>
        more?.call(input) ??
        switch (input) {
          GetChatRequest() => GetChatResponse(chat: c, status: status),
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
  expect(find.byType(ChatSheet), findsOne);
  return (phone, fake);
}

void main() {
  setUpAll(loadFonts);

  testWidgets('Archive closes the sheet first, and its question still asks '
      'from the chat', (tester) async {
    final (phone, fake) = await _sheet(
      tester,
      status: ChatStatus(),
      more: (input) => input is ListTerminalsRequest
          ? ListTerminalsResponse(
              terminals: [Terminal(id: 't', program: 'npm run dev')],
            )
          : null,
    );
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatSheet), findsNothing);
    expect(find.text('Archive the chat?'), findsOne);
    await tester.tap(find.widgetWithText(Button, 'Archive'));
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<ArchiveChatRequest>().single.chatId, 'a');
    await endPhone(tester, phone);
  });

  testWidgets('Sleep closes the sheet first, and asks while its background '
      'tasks run', (tester) async {
    final (phone, fake) = await _sheet(
      tester,
      status: ChatStatus(canSleep: true, background: 1),
      more: (input) => input is SleepChatRequest ? SleepChatResponse() : null,
    );
    await tester.tap(find.text('Sleep'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatSheet), findsNothing);
    expect(find.text('Sleep the chat?'), findsOne);
    await tester.tap(find.widgetWithText(Button, 'Sleep'));
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<SleepChatRequest>().single.chatId, 'a');
    await endPhone(tester, phone);
  });

  testWidgets('Pin closes the sheet at once, before the daemon answers', (
    tester,
  ) async {
    final held = Completer<PinChatsResponse>();
    final (phone, _) = await _sheet(
      tester,
      status: ChatStatus(),
      more: (input) => input is PinChatsRequest ? held.future : null,
    );
    await tester.tap(find.text('Pin'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatSheet), findsNothing);
    expect(phone.daemon!.chats['a']!.pin, 1);
    held.complete(PinChatsResponse());
    await tester.pumpAndSettle();
    await endPhone(tester, phone);
  });

  testWidgets('Wake is busy until the chat woke, then the sheet closes', (
    tester,
  ) async {
    final held = Completer<WakeChatResponse>();
    final (phone, _) = await _sheet(
      tester,
      status: ChatStatus(asleep: true),
      more: (input) => input is WakeChatRequest ? held.future : null,
    );
    await tester.tap(find.text('Wake'));
    await tester.pump();
    await tester.pump(Waits.loading);
    expect(
      find.descendant(
        of: find.byType(ChatSheet),
        matching: find.byType(Spinner),
      ),
      findsOne,
    );
    held.complete(WakeChatResponse());
    await tester.pumpAndSettle();
    expect(find.byType(ChatSheet), findsNothing);
    await endPhone(tester, phone);
  });

  testWidgets('a move into a folder that asks trust ends saying where to '
      'approve it', (tester) async {
    final (phone, _) = await _sheet(
      tester,
      status: ChatStatus(),
      more: (input) => input is CheckFolderRequest
          ? CheckFolderResponse(
              runs: [FolderRun(file: '.claude/settings.json', what: 'a hook')],
            )
          : null,
    );
    final d = phone.daemon!;
    await expectLater(
      d.moveChat(d.chats['a']!, '/Users/me/greenhouse'),
      throwsA(
        isA<TrustOnComputer>().having(
          (e) => '$e',
          'words',
          contains('Move it from your Mac'),
        ),
      ),
    );
    expect(d.trustAsk, isNull);
    await endPhone(tester, phone);
  });
}
