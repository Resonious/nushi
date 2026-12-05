import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat_looks.dart';
import 'package:nushi/composer/drafts.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/settings/settings.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// A side chat the daemon keeps comes back (daemon_side_back.dart): after
// a relaunch, as the chats are listed, and after the daemon's restart,
// once its status names it again; as it was left, with its box.

/// Drafts kept in memory: [kept] as the last launch left them.
final class _Store implements DraftStore {
  new([Map<String, Map<String, Object?>>? kept]) : kept = kept ?? {};
  Map<String, Map<String, Object?>> kept;

  @override
  Future<Map<String, Map<String, Object?>>> load() async => kept;

  @override
  Future<void> save(Map<String, Map<String, Object?>> drafts) async =>
      kept = drafts;

  @override
  bool get textOnly => true;

  @override
  String? keepImage(ImageData image) => null;

  @override
  ImageData? image(String name) => null;
}

/// The daemon with chat c and its side chat `side`, which c's status
/// names when [named]; asked in it, and answered.
FakeDaemon _fake({bool named = true}) {
  final fake = FakeDaemon([
    chat(
      'c',
      'claude',
      'Bakery till totals',
      status: ChatStatus(canFork: true, sideChat: named ? 'side' : ''),
    ),
  ]);
  fake.chatItems['c'] = [userSays('u1', 'Add a total for the loaves.')];
  fake.chatItems['side'] = [
    userSays('u2', 'Why four each?'),
    agentSays('a2', 'The price list has no rye yet.'),
  ];
  if (named) fake.sides['side'] = 'c';
  return fake;
}

/// The app on [fake] with [store]'s drafts, chat c picked.
Future<Daemon> _launch(
  WidgetTester tester,
  FakeDaemon fake,
  DraftStore store,
) async {
  viewport(tester, const Size(1400, 800));
  final d = await fake.connect(tester, drafts: Drafts(store));
  d.select('c');
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return d;
}

void main() {
  setUpAll(loadFonts);

  for (final hidden in [false, true]) {
    testWidgets('after a relaunch the side chat comes back '
        '${hidden ? 'hidden' : 'shown'}, with its box', (tester) async {
      chatLooks.value = {'c': ChatLook(sideHidden: hidden)};
      final store = _Store({
        'c': {
          'side': {'text': 'And the croissants?'},
        },
      });
      final d = await _launch(tester, _fake(), store);
      final c = d.chats['c']!;
      final side = c.side.value;
      expect(side?.id, 'side');
      expect(side!.items.map((it) => it.text), contains('Why four each?'));
      expect(side.draft.text.text, 'And the croissants?');
      expect(c.sideHidden.value, hidden);
      expect(find.text('Why four each?'), hidden ? findsNothing : findsOne);
      await tester.pump(Waits.save);
      await closeView(tester, d);
    }, variant: onMac);
  }

  testWidgets('after the daemon restarts, the side chat shows again once '
      'the status names it', (tester) async {
    final fake = _fake();
    final store = _Store();
    final d = await _launch(tester, fake, store);
    final c = d.chats['c']!;
    expect(c.side.value?.id, 'side');
    c.side.value!.draft.text.text = 'And the croissants?';
    await tester.pump(Waits.save);

    // The new daemon hasn't loaded it yet: the chat names none.
    fake.sides.clear();
    fake.chats.first.status = ChatStatus(canFork: true);
    await fake.restart(tester);
    expect(c.side.value, isNull);

    // Its chat reopened, and its side chat with it.
    fake.sides['side'] = 'c';
    fake.emit(
      EventsResponse(
        chatId: 'c',
        seq: Int64(9),
        status: ChatStatus(canFork: true, sideChat: 'side'),
      ),
    );
    await tester.pumpAndSettle();
    final back = c.side.value;
    expect(back?.id, 'side');
    expect(back!.loaded, isTrue);
    expect(back.draft.text.text, 'And the croissants?');
    expect(find.text('The price list has no rye yet.'), findsOne);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a side chat closed with its × doesn’t come back from a '
      'status sent before the ×', (tester) async {
    final fake = _fake()
      ..on(
        (input) =>
            input is ArchiveSideChatRequest ? ArchiveSideChatResponse() : null,
      );
    final d = await _launch(tester, fake, _Store());
    final c = d.chats['c']!;
    await d.archiveSide(c);
    fake.sides.clear();
    await tester.pumpAndSettle();
    expect(c.side.value, isNull);
    fake.emit(
      EventsResponse(
        chatId: 'c',
        seq: Int64(9),
        status: ChatStatus(canFork: true, sideChat: 'side'),
      ),
    );
    await tester.pumpAndSettle();
    expect(c.side.value, isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('an older daemon names none: a restart ends the side chat, '
      'as before', (tester) async {
    final fake = _fake(named: false);
    final d = await _launch(tester, fake, _Store());
    final c = d.chats['c']!;
    await d.openSide(c);
    await tester.pumpAndSettle();
    expect(c.side.value?.id, 'side');
    fake.sides.clear();
    await fake.restart(tester);
    expect(c.side.value, isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('the phone shows no side chat', (tester) async {
    viewport(tester, const Size(390, 844), ratio: 2);
    final phone = await startPhone(tester, _fake());
    expect(phone.daemon!.chats['c']!.side.value, isNull);
    expect(find.text('Why four each?'), findsNothing);
    await endPhone(tester, phone);
  });
}
