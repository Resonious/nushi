// A chat's transcript while it can't be seen yet (TranscriptLoading): its
// snapshot on its way, a chat that slept replaying with no copy, or the
// list filling in, unseen, to the place it was read at. A spinner and
// words past Waits.loading, never for a quick open, how far the fill has
// come once that is known, and a failed load's reason; on the phone its
// skeleton, which stays from before the snapshot
// (`make renders TEST=test/chat_loading_test.dart`).
import 'dart:async';

import 'package:connectrpc/connect.dart' as connect;
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat_looks.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/phone/chat_screen.dart';
import 'package:nushi/phone/phone_app.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/items.dart';
import 'package:nushi/transcript/scroll_anchor.dart';
import 'package:nushi/transcript/transcript.dart';
import 'package:nushi/transcript/transcript_loading.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'long_chat.dart';
import 'paged_chat.dart';

final Chat _chat = chat('c', 'claude', 'Plan the garden beds');

final _items = [
  Item(
    id: 'u',
    kind: ItemKind.ITEM_KIND_USER_MESSAGE,
    text: 'Where do the tomatoes go?',
  ),
  Item(
    id: 'a',
    kind: ItemKind.ITEM_KIND_AGENT_MESSAGE,
    text: 'The south bed gets the most sun, so the tomatoes go there.',
  ),
];

const _step = Duration(milliseconds: 16);

final Finder _loading = find.byType(TranscriptLoading);

/// Whether the transcript's list is drawn (not unseen while it fills in).
bool _listSeen() => find
    .ancestor(
      of: find.byType(SingleChildScrollView),
      matching: find.byType(Opacity),
    )
    .evaluate()
    .every((e) => (e.widget as Opacity).opacity > 0);

int _built() => find.byType(ItemView, skipOffstage: false).evaluate().length;

/// The window on [listed] ([_chat]), its GetChat answered by [getChat];
/// one frame in.
Future<Daemon> _open(
  WidgetTester tester,
  Object? Function(GetChatRequest) getChat, {
  double width = 1700,
  Brightness brightness = Brightness.dark,
  Chat? listed,
  FakeDaemon? fake,
}) async {
  viewport(tester, Size(width, 900), brightness: brightness);
  sidebarHidden.value = true;
  final d =
      await (fake ?? FakeDaemon([listed ?? _chat])
            ..on((input) => input is GetChatRequest ? getChat(input) : null))
          .connect(tester);
  d.select('c');
  await tester.pumpWidget(NushiApp(daemon: d));
  return d;
}

void main() {
  setUpAll(loadFonts);
  _phone();

  testWidgets('a slow snapshot shows the loading look past the wait, gone '
      'as the items come', (tester) async {
    final held = Completer<GetChatResponse>();
    final d = await _open(tester, (_) => held.future);
    // Under the wait: nothing yet, so a quick open never flashes it.
    await tester.pump(Waits.loading - const Duration(milliseconds: 20));
    expect(_loading, findsNothing);
    await tester.pump(const Duration(milliseconds: 40));
    final semantics = tester.ensureSemantics();
    await tester.pump();
    expect(_loading, findsOneWidget);
    expect(find.text('Loading the chat…'), findsOneWidget);
    expect(find.bySemanticsLabel('Loading the chat'), findsOneWidget);
    semantics.dispose();
    // No total is known while the snapshot is on its way: no number.
    expect(_percent(tester), isNull);

    held.complete(GetChatResponse(chat: _chat, items: _items));
    await tester.pump();
    await tester.pump();
    expect(_loading, findsNothing);
    expect(find.textContaining('the tomatoes go there'), findsOneWidget);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a quick open never shows the loading look', (tester) async {
    final d = await _open(
      tester,
      (_) => GetChatResponse(chat: _chat, items: _items),
    );
    for (var i = 0; i < 30; i++) {
      await tester.pump(_step);
      expect(_loading, findsNothing, reason: 'frame $i');
    }
    expect(find.textContaining('the tomatoes go there'), findsOneWidget);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a failed load says why where the transcript would be, once', (
    tester,
  ) async {
    final d = await _open(
      tester,
      (_) => throw connect.ConnectException(
        connect.Code.unavailable,
        'The daemon took too long to answer.',
      ),
    );
    await tester.pump();
    await tester.pump();
    const line =
        "Couldn't load the chat, trying again: The daemon took too long "
        'to answer.';
    expect(
      find.descendant(of: _loading, matching: find.text(line)),
      findsOneWidget,
    );
    // Not said again over the box.
    expect(find.text(line), findsOneWidget);
    await closeView(tester, d);
    await tester.pump(const Duration(seconds: 3)); // the retry's wait
  }, variant: onMac);

  for (final slept in [true, false]) {
    testWidgets(
      slept
          ? 'a chat that slept, reopening with no copy, shows the look '
                'while its agent replays, gone as the items come'
          : 'a new chat starting its agent shows no look',
      (tester) async {
        final listed = chat(
          'c',
          'claude',
          'Plan the garden beds',
          status: ChatStatus(asleep: slept),
        );
        // Its snapshot holds nothing, the agent busy with no turn's start:
        // reopening (with no copy kept) or starting.
        final fake = FakeDaemon([listed]);
        final d = await _open(
          tester,
          (_) => GetChatResponse(chat: listed, status: ChatStatus(busy: true)),
          fake: fake,
        );
        await tester.pump();
        await tester.pump(Waits.loading * 2);
        await tester.pump(); // the frame the wait's end asks for
        expect(d.chats['c']!.loaded, isTrue);
        if (!slept) {
          expect(_loading, findsNothing);
          await closeView(tester, d);
          return;
        }
        expect(_loading, findsOneWidget);
        expect(find.text('Loading the chat…'), findsOneWidget);
        expect(_percent(tester), isNull, reason: 'no total is known');
        // The replay's items come; the reopen ends.
        for (final (i, item) in _items.indexed) {
          fake.emit(
            EventsResponse(
              chatId: 'c',
              seq: Int64(i + 1),
              item: ItemEvent(item: item, index: i),
            ),
          );
        }
        fake.emit(
          EventsResponse(chatId: 'c', seq: Int64(3), status: ChatStatus()),
        );
        await tester.pump();
        await tester.pump();
        expect(_loading, findsNothing);
        expect(find.textContaining('the tomatoes go there'), findsOneWidget);
        await closeView(tester, d);
      },
      variant: onMac,
    );
  }

  testWidgets('a chat put back where it was read shows how far the fill has '
      'come, its first frame building nothing more', (tester) async {
    final all = longChat('c', turns: 100);
    chatLooks.value = {
      'c': ChatLook(anchor: ScrollAnchor('c-u2', 0, all.length)),
    };
    final paged = PagedChat(_chat, all);
    viewport(tester, const Size(1400, 900));
    sidebarHidden.value = true;
    final d = await (FakeDaemon([_chat])..on(paged.answer)).connect(tester);
    if (d.selectedId == null) d.select('c');
    await tester.pumpWidget(NushiApp(daemon: d));
    await tester.pump();
    await tester.pump(); // the snapshot in, its first entries built
    expect(_listSeen(), isFalse, reason: 'unseen while it fills in');
    expect(_loading, findsNothing);

    // The frames run long while it fills in: the look comes on in the
    // first frame past the wait.
    var was = _built();
    var tries = 0;
    while (_loading.evaluate().isEmpty) {
      was = _built();
      await tester.pump(const Duration(milliseconds: 60));
      expect(++tries, lessThan(5), reason: 'it shows past the wait');
    }
    expect(_built(), was, reason: 'the look paints before more is built');
    final first = _percent(tester);
    expect(first, isNotNull);
    // A render's frames go on filling in: the number below is from here.
    await render(tester, find.byType(NushiApp), 'chat_filling_1400_light');

    var last = first!;
    while (_loading.evaluate().isNotEmpty) {
      await tester.pump(_step);
      if (_loading.evaluate().isEmpty) break;
      final p = _percent(tester)!;
      expect(p, greaterThanOrEqualTo(last), reason: 'it only goes up');
      last = p;
      expect(++tries, lessThan(60));
    }
    if (!rendering) expect(last, greaterThan(first)); // a render fills it
    expect(_listSeen(), isTrue);
    expect(anchorOf(d.chats['c']!)?.item, 'c-u2');
    await closeView(tester, d);
  }, variant: onMac);

  for (final width in [1700.0, 720.0]) {
    for (final b in renderThemes) {
      final name = '${width.round()}_${b.name}';
      testWidgets('the loading look in the window at $name', (tester) async {
        final held = Completer<GetChatResponse>();
        final d = await _open(
          tester,
          (_) => held.future,
          width: width,
          brightness: b,
        );
        await tester.pump(Waits.loading * 2);
        expect(_loading, findsOneWidget);
        expectTextInside(tester, width);
        await render(tester, find.byType(NushiApp), 'chat_loading_$name');
        held.complete(GetChatResponse(chat: _chat, items: _items));
        await tester.pump();
        await closeView(tester, d);
      }, variant: onMac);
    }
  }
}

void _phone() {
  for (final b in renderThemes) {
    testWidgets(
      'the phone: its skeleton stays, with how much is built, while the '
      'chat fills in to where it was left; never blank (${b.name})',
      (tester) async {
        final held = Completer<GetChatResponse>();
        final long = chat('l', 'claude', 'Sort the seed packets');
        final p = await startPhone(
          tester,
          FakeDaemon([long])
            ..on((input) => input is GetChatRequest ? held.future : null),
          brightness: b,
          still: true,
        );
        final d = p.daemon!;
        // Left scrolled up earlier in this run, far from its bottom.
        d.chats['l']!.kept = 100000;
        await tester.tap(find.text('Sort the seed packets'));
        await frames(tester, 10, const Duration(milliseconds: 50));
        expect(_skeleton, findsOneWidget);
        expect(_inTranscript(_skeleton), findsNothing, reason: 'the screen');

        held.complete(
          GetChatResponse(chat: long, items: longChat('l', turns: 400)),
        );
        // Every frame from here, the snapshot's included, shows a skeleton
        // or the chat. The first with the transcript is the hand-over: its
        // own skeleton there, the list unseen behind it.
        var handedOver = false;
        var counted = false;
        for (var i = 0; i < 80; i++) {
          await tester.pump(i == 0 ? null : _step);
          final skeleton = _skeleton.evaluate().isNotEmpty;
          final transcript = find.byType(Transcript).evaluate().isNotEmpty;
          if (transcript && !handedOver) {
            handedOver = true;
            expect(_inTranscript(_skeleton), findsOneWidget);
            expect(_listSeen(), isFalse, reason: 'frame $i');
          }
          expect(_loading, findsNothing, reason: "the Mac's look");
          if (skeleton && !counted && _phonePercent() != null) {
            counted = true;
            await render(
              tester,
              find.byType(PhoneApp),
              'phone_chat_filling_${b.name}',
            );
          }
          if (!skeleton) {
            expect(_listSeen(), isTrue, reason: 'frame $i: blank, not seen');
            break;
          }
        }
        expect(handedOver, isTrue);
        expect(counted, isTrue, reason: 'it said how much is built');
        expect(_skeleton, findsNothing);
        expect(_listSeen(), isTrue);
        await endPhone(tester, p);
      },
    );
  }

  testWidgets('the phone: a chat loaded this run, opened again a little '
      'scrolled up, fills in with no flash of the skeleton', (tester) async {
    final long = chat('l', 'claude', 'Sort the seed packets');
    final p = await startPhone(
      tester,
      FakeDaemon([long])..on(
        (input) => input is GetChatRequest
            ? GetChatResponse(chat: long, items: longChat('l', turns: 30))
            : null,
      ),
      still: true,
    );
    final d = p.daemon!;
    await tester.tap(find.text('Sort the seed packets'));
    await frames(tester, 30, _step);
    expect(d.chats['l']!.loaded, isTrue);
    await tester.tap(find.bySemanticsLabel('Back').first);
    await frames(tester, 30, _step);

    d.chats['l']!.kept = 3000;
    await tester.tap(find.text('Sort the seed packets'));
    var unseen = 0;
    for (var i = 0; i < 30; i++) {
      await tester.pump(_step);
      expect(_skeleton, findsNothing, reason: 'frame $i');
      expect(_loading, findsNothing, reason: 'frame $i');
      if (find.byType(Transcript).evaluate().isNotEmpty && !_listSeen()) {
        unseen++;
      }
    }
    expect(unseen, greaterThan(0), reason: 'it filled in, unseen');
    expect(_listSeen(), isTrue);
    await endPhone(tester, p);
  });
}

final Finder _skeleton = find.byType(TranscriptSkeleton);

Finder _inTranscript(Finder f) =>
    find.descendant(of: find.byType(Transcript), matching: f);

/// The number the phone's skeleton shows, if any.
int? _phonePercent() {
  final line = find
      .descendant(of: _skeleton, matching: find.textContaining('%'))
      .evaluate()
      .map((e) => (e.widget as Text).data!)
      .firstOrNull;
  return line == null
      ? null
      : int.parse(RegExp(r'(\d+)%').firstMatch(line)!.group(1)!);
}

/// The number the loading look shows, if any.
int? _percent(WidgetTester tester) {
  // The room kept for "100%" is a Text too, drawn clear.
  final shown = find
      .descendant(of: _loading, matching: find.textContaining('%'))
      .evaluate()
      .map((e) => e.widget as Text)
      .where((t) => t.style?.color != Colors.transparent);
  if (shown.isEmpty) return null;
  return int.parse(shown.single.data!.replaceAll('%', ''));
}
