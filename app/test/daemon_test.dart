import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/review.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/context_cache.dart';
import 'package:nushi/composer/code_runs.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/settings/settings.dart';

import 'fake_daemon.dart';
import 'fake_shells.dart';

/// A daemon with chat "a"; the chat list and StartChat answer once [list]
/// and [start] complete, when given.
FakeDaemon _fake({
  Completer<ListChatsResponse>? list,
  Completer<StartChatResponse>? start,
}) =>
    FakeDaemon([Chat(id: 'a', folder: '/x', agent: 'claude')])
      ..answer = (input) => switch (input) {
        ListChatsRequest() when list != null => list.future,
        GetChatRequest() => GetChatResponse(seq: Int64(1)),
        StartChatRequest() when start != null => start.future,
        ForkChatRequest() => ForkChatResponse(chatId: 'side'),
        _ => null,
      };

void main() {
  test('events go to their chat, side chat or terminals', () async {
    final fake = _fake();
    final d = Daemon(transport: fake);
    addTearDown(d.dispose);
    Future<void> send(EventsResponse e) async {
      fake.emit(e);
      await pumpEventQueue();
    }

    await pumpEventQueue(); // live: the chats are listed
    expect(d.chats.keys, ['a']);
    expect(d.chats['a']!.agentName, 'Claude');

    d.select('a');
    await pumpEventQueue();
    Item item(String text) =>
        Item(id: 'm', kind: ItemKind.ITEM_KIND_AGENT_MESSAGE, text: text);
    await send(
      EventsResponse(
        chatId: 'a',
        seq: Int64(2),
        item: ItemEvent(item: item('hi')),
      ),
    );
    expect(d.chats['a']!.items.single.text, 'hi');

    await d.openSide(d.chats['a']!);
    final side = d.chats['a']!.side.value!;
    await pumpEventQueue();
    await send(
      EventsResponse(
        chatId: 'side',
        seq: Int64(2),
        item: ItemEvent(item: item('aside')),
      ),
    );
    expect(side.items.single.text, 'aside');
    expect(d.chats['a']!.items.single.text, 'hi');

    await send(
      EventsResponse(
        chatId: 'a',
        terminals: ChatTerminals(
          terminals: [Terminal(id: 't', chatId: 'a')],
        ),
      ),
    );
    expect(d.terminals.of('a')!.single.id, 't');

    await send(
      EventsResponse(
        chatId: 'b',
        chat: Chat(id: 'b', folder: '/y', scratch: true),
      ),
    );
    expect(d.chats['b']!.scratch, isTrue);

    changeScopes.value = {'a': 'branch'};
    pullSeenComments.value = {
      'a': {'p': 1},
    };
    await send(EventsResponse(chatId: 'a', removed: true));
    expect(d.chats.keys, ['b']);
    expect(d.selectedId, isNull);
    expect(changeScopes.value, isEmpty);
    expect(chatsKept(), isEmpty);
  });

  test("a chat's record tells its ChatState once: a rename alone, or a "
      'pin, a color and a linked pull request together', () async {
    final fake = _fake();
    final d = Daemon(transport: fake);
    addTearDown(d.dispose);
    await pumpEventQueue();
    final chat = d.chats['a']!;
    var told = 0;
    chat.addListener(() => told++);
    Future<void> record(Chat c) async {
      fake.emit(EventsResponse(chatId: 'a', chat: c));
      await pumpEventQueue();
    }

    await record(
      Chat(id: 'a', folder: '/x', agent: 'claude', title: 'Renamed'),
    );
    expect(chat.title, 'Renamed');
    expect(told, 1);

    await record(
      Chat(
        id: 'a',
        folder: '/x',
        agent: 'claude',
        title: 'Renamed',
        pin: 2,
        color: 'blue',
        pull: GitHubLink(host: 'github.com', repo: 'o/r', number: 7),
      ),
    );
    expect(chat.pin, 2);
    expect(chat.color, isNotNull);
    expect(chat.pull?.number, 7);
    expect(told, 2);
  });

  test('places: Settings opens over the place and shuts leaving it; '
      'going elsewhere or picking a chat shuts it; Jira and GitHub go back '
      'to the chat', () {
    final d = Daemon(transport: _fake());
    addTearDown(d.dispose);
    d
      ..go(const JiraPlace())
      ..openSettings(section: SettingsSection.mcp, folder: '/x')
      ..openSettings(section: SettingsSection.skills);
    expect(d.settingsOpen, const SettingsAt(SettingsSection.skills));
    expect(d.place, const JiraPlace());
    expect(d.mcpFolder, '/x');
    d.closeSettings();
    expect(d.settingsOpen, isNull);
    expect(d.place, const JiraPlace());
    d.toggle(const JiraPlace());
    expect(d.place, const ChatPlace());
    d.toggle(const GitHubPlace());
    expect(d.place, const GitHubPlace());
    d.toggleSettings(); // the section shown last
    expect(d.settingsOpen, const SettingsAt(SettingsSection.skills));
    d.toggleSettings();
    expect(d.settingsOpen, isNull);
    d
      ..openSettings()
      ..go(const JiraPlace());
    expect(d.settingsOpen, isNull, reason: 'going elsewhere shuts it');
    d
      ..openSettings()
      ..select('a');
    expect(d.settingsOpen, isNull, reason: 'picking a chat shuts it');
    expect(d.place, const ChatPlace());
  });

  test('a side chat: one fork at a time; closing it tells the daemon and '
      'the chat', () async {
    final fake = _fake();
    final d = Daemon(transport: fake);
    addTearDown(d.dispose);
    await pumpEventQueue(); // live: the chats are listed
    final chat = d.chats['a']!;
    // The second while the first forks: no second fork.
    await Future.wait([d.openSide(chat), d.openSide(chat)]);
    expect(fake.calls.whereType<ForkChatRequest>(), hasLength(1));
    final side = chat.side.value!;
    expect((side.id, side.agent), ('side', 'claude'));
    expect(d.sides, [side]);
    await d.openSide(chat); // it has one
    expect(fake.calls.whereType<ForkChatRequest>(), hasLength(1));

    var told = 0;
    chat.side.addListener(() => told++);
    d.closeSide(chat);
    expect((chat.side.value, told), (null, 1));
    expect(d.sides, isEmpty);
    await pumpEventQueue();
    expect(fake.calls.whereType<CloseSideChatRequest>().single.chatId, 'side');
  });

  for (final (code, ends) in [
    (Code.notFound, true),
    (Code.unavailable, false),
  ]) {
    test('a side chat reloaded after a reconnect ends only when the daemon '
        'has no such chat (${code.name})', () async {
      ConnectException? sideFails;
      final fake = FakeDaemon([Chat(id: 'a', folder: '/x', agent: 'claude')])
        ..answer = (input) => switch (input) {
          GetChatRequest(chatId: 'side') when sideFails != null =>
            throw sideFails,
          GetChatRequest() => GetChatResponse(seq: Int64(1)),
          ForkChatRequest() => ForkChatResponse(chatId: 'side'),
          _ => null,
        };
      final d = Daemon(transport: fake);
      addTearDown(d.dispose);
      await pumpEventQueue(); // live: the chats are listed
      final chat = d.chats['a']!;
      await d.openSide(chat);
      await pumpEventQueue();
      final side = chat.side.value!;
      side.draft.text.text = 'And the fragment?';
      sideFails = ConnectException(code, 'it failed');
      fake.down = true; // the link lost
      await pumpEventQueue();
      fake.down = false;
      await d.ping(); // back: the side chat loads again, and fails
      await pumpEventQueue();
      if (ends) {
        expect(chat.side.value, isNull);
        expect(d.sides, isEmpty);
      } else {
        expect(chat.side.value, side);
        expect(d.sides, [side]);
        expect(side.loadError, isNotEmpty);
        expect(side.draft.text.text, 'And the fragment?');
      }
    });
  }

  testWidgets('a load that fails while connected tries again by itself: '
      'the chat shown, and an open side chat', (tester) async {
    var fails = true;
    final fake = FakeDaemon([Chat(id: 'a', folder: '/x', agent: 'claude')])
      ..answer = (input) => switch (input) {
        GetChatRequest() when fails => throw ConnectException(
          Code.deadlineExceeded,
          'took too long',
        ),
        GetChatRequest(:final chatId) => GetChatResponse(
          seq: Int64(1),
          items: [agentSays('$chatId-1', 'hi')],
        ),
        ForkChatRequest() => ForkChatResponse(chatId: 'side'),
        _ => null,
      };
    final d = await fake.connect(tester);
    final chat = d.chats['a']!;
    d.select('a');
    await tester.pump();
    expect(chat.loadError, contains('took too long'));
    expect(chat.loaded, isFalse);
    fails = false;
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(chat.loaded, isTrue);
    expect(chat.loadError, isEmpty);

    fails = true;
    await d.openSide(chat);
    await tester.pump();
    final side = chat.side.value!;
    expect(side.loadError, contains('took too long'));
    fails = false;
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(side.loaded, isTrue);
    expect(side.loadError, isEmpty);
    d.dispose(); // its pings' timer
  });

  test("a deleted chat's owners let go: its commands' terminals unfollowed, "
      'its dev servers no longer listed', () async {
    final fake = FakeDaemon([Chat(id: 'a', folder: '/x', agent: 'claude')]);
    final shells = FakeShells(fake);
    addTearDown(shells.close);
    final d = Daemon(transport: fake);
    addTearDown(d.dispose);
    await pumpEventQueue(); // live: the chats are listed
    final chat = d.chats['a']!;
    final run = await chat.runs.command(d.terminals, 'npm run dev');
    await d.devServers.load('a');
    await pumpEventQueue();
    expect(shells.attached(run.terminalId), isTrue);
    expect(d.devServers.of('a'), isNotNull);
    fake.emit(EventsResponse(chatId: 'a', removed: true));
    await pumpEventQueue();
    expect(d.chats, isEmpty);
    expect(shells.attached(run.terminalId), isFalse);
    expect(d.devServers.of('a'), isNull);
  });

  testWidgets("a deleted chat's state is disposed after the frame that "
      'drops it', (tester) async {
    final fake = FakeDaemon([Chat(id: 'a', folder: '/x', agent: 'claude')]);
    final d = await fake.connect(tester);
    final chat = d.chats['a']!;
    fake.emit(EventsResponse(chatId: 'a', removed: true));
    await tester.pump(); // the event comes
    expect(d.chats, isEmpty);
    // Whole until the frame that drops its views has been drawn.
    expect(() => ChangeNotifier.debugAssertNotDisposed(chat), returnsNormally);
    await tester.pump();
    for (final n in <ChangeNotifier>[chat, chat.pane]) {
      expect(
        () => ChangeNotifier.debugAssertNotDisposed(n),
        throwsFlutterError,
      );
    }
    // A side chat's fork and the agent's commit message may answer after
    // the chat went (openSide, CommitBox): what they set takes it.
    expect(() {
      chat.sideHidden.value = false;
      chat.side.value = ChatState('s', '/x');
      chat.commitMessage.text = 'Late';
    }, returnsNormally);
    d.dispose();
  });

  test('a chat deleted while the app was away: what was kept goes', () async {
    // Kept from an earlier run for "a", listed, and "gone", deleted since.
    ReviewComment comment(String chat) => ReviewComment(
      id: chat,
      where: 'branch',
      path: 'main.go',
      old: false,
      start: 1,
      end: 1,
      quote: 'x',
      text: 'why?',
    );
    // Every pref kept by chat has something for both.
    changeScopes.value = {'a': 'branch', 'gone': 'branch'};
    terminalChats.value = {'a', 'gone'};
    sidebarChats.value = {
      '/x': ['gone', 'a'],
    };
    chatOpened.value = {'a': 1, 'gone': 2};
    pinnedFiles.value = {
      'a': ['notes.md'],
      'gone': ['notes.md'],
    };
    pullSeenComments.value = {
      'a': {'p': 1},
      'gone': {'p': 2},
    };
    setComments('a', [comment('a')]);
    setComments('gone', [comment('gone')]);
    final context = GetContextUsageResponse(
      categories: [
        ContextCategory(name: 'Messages', tokens: Int64(5), part: 'messages'),
      ],
    );
    rememberContext('a', context);
    rememberContext('gone', context);
    addTearDown(() => forgetContext('a'));

    final fake = _fake();
    final d = Daemon(transport: fake);
    addTearDown(d.dispose);
    await pumpEventQueue(); // live: the chats are listed
    expect(d.chats.keys, ['a']);
    expect(changeScopes.value.keys, ['a']);
    expect(terminalChats.value, {'a'});
    expect(sidebarChats.value, {
      '/x': ['a'],
    });
    expect(chatsKept(), {'a'});
    expect(reviews.value.keys, ['a']);
    expect(rememberedContexts, contains('a'));
    expect(rememberedContexts, isNot(contains('gone')));
  });

  test("a chat whose record the daemon couldn't read: what's kept "
      'stays', () async {
    ReviewComment comment(String chat) => ReviewComment(
      id: chat,
      where: 'branch',
      path: 'main.go',
      old: false,
      start: 1,
      end: 1,
      quote: 'x',
      text: 'why?',
    );
    changeScopes.value = {'a': 'branch', 'bad': 'branch', 'gone': 'branch'};
    chatOpened.value = {'a': 1, 'bad': 2, 'gone': 3};
    setComments('bad', [comment('bad')]);
    setComments('gone', [comment('gone')]);
    addTearDown(() => setComments('bad', []));
    final fake = FakeDaemon([Chat(id: 'a', folder: '/x', agent: 'claude')])
      ..answer = (input) => switch (input) {
        // API 144: the daemon names "bad", whose file didn't read.
        ListChatsRequest() => ListChatsResponse(
          chats: [Chat(id: 'a', folder: '/x', agent: 'claude')],
          unreadable: ['bad'],
        ),
        GetChatRequest() => GetChatResponse(seq: Int64(1)),
        _ => null,
      };
    final d = Daemon(transport: fake);
    addTearDown(d.dispose);
    await pumpEventQueue(); // live: the chats are listed
    expect(d.chats.keys, ['a']); // not a chat it can show
    expect(changeScopes.value.keys, unorderedEquals(['a', 'bad']));
    expect(chatOpened.value.keys, unorderedEquals(['a', 'bad']));
    expect(reviews.value.keys, ['bad']);
  });

  test('a listed chat whose record stops reading after a restart leaves '
      'the list, its comments kept', () async {
    setComments('bad', [
      ReviewComment(
        id: 'bad',
        where: 'branch',
        path: 'main.go',
        old: false,
        start: 1,
        end: 1,
        quote: 'x',
        text: 'why?',
      ),
    ]);
    addTearDown(() => setComments('bad', []));
    final a = Chat(id: 'a', folder: '/x', agent: 'claude');
    var unreadable = false; // the restarted daemon can't read "bad"
    late StreamController<EventsResponse> events;
    final fake = FakeDaemon([a])
      ..streams = ((input) => input is EventsRequest
          ? (events = StreamController()..add(EventsResponse())).stream
          : null)
      ..answer = (input) => switch (input) {
        ListChatsRequest() => ListChatsResponse(
          chats: [
            a,
            if (!unreadable) Chat(id: 'bad', folder: '/x'),
          ],
          unreadable: [if (unreadable) 'bad'],
        ),
        GetChatRequest() => GetChatResponse(seq: Int64(1)),
        _ => null,
      };
    final d = Daemon(transport: fake);
    addTearDown(d.dispose);
    await pumpEventQueue(); // live: the chats are listed
    d.select('bad');
    await pumpEventQueue();
    expect(d.chats.keys, unorderedEquals(['a', 'bad']));
    unreadable = true;
    await events.close();
    await pumpEventQueue();
    await d.ping(); // back, on a daemon with no chat "bad"
    await pumpEventQueue();
    expect(d.chats.keys, ['a']);
    expect(d.selectedId, isNull);
    expect(reviews.value.keys, ['bad']);
  });

  test('events while the list is on its way come after it', () async {
    final list = Completer<ListChatsResponse>();
    final fake = _fake(list: list);
    final d = Daemon(transport: fake);
    addTearDown(d.dispose);
    await pumpEventQueue(); // live: the chats are listed
    // The turn ends after the list was read, and before it arrives; a chat
    // starts meanwhile too.
    fake
      ..emit(
        EventsResponse(
          chatId: 'a',
          seq: Int64(9),
          status: ChatStatus(busy: false),
        ),
      )
      ..emit(
        EventsResponse(
          chatId: 'b',
          chat: Chat(id: 'b', folder: '/y'),
        ),
      );
    await pumpEventQueue();
    list.complete(
      ListChatsResponse(
        chats: [Chat(id: 'a', folder: '/x', status: ChatStatus(busy: true))],
      ),
    );
    await pumpEventQueue();
    expect(d.chats.keys.toSet(), {'a', 'b'});
    expect(d.chats['a']!.busy, isFalse);
  });

  for (final staleFirst in [true, false]) {
    test('a list from a dropped subscription does nothing: a chat started '
        'meanwhile stays (stale list answers '
        '${staleFirst ? 'first' : 'last'})', () async {
      final a = Chat(id: 'a', folder: '/x', agent: 'claude');
      final lists = <Completer<ListChatsResponse>>[];
      final fake = FakeDaemon([a])
        ..answer = (input) => switch (input) {
          ListChatsRequest() => (lists..add(Completer())).last.future,
          GetChatRequest() => GetChatResponse(seq: Int64(1)),
          _ => null,
        };
      final d = Daemon(transport: fake);
      addTearDown(d.dispose);
      await pumpEventQueue(); // live: the first list is on its way
      fake.down = true; // its stream drops meanwhile
      await pumpEventQueue();
      fake.down = false;
      await d.ping(); // subscribes again: a second list
      await pumpEventQueue();
      expect(lists, hasLength(2));
      // A chat starts after both lists were read.
      fake.emit(
        EventsResponse(
          chatId: 'b',
          chat: Chat(id: 'b', folder: '/y'),
        ),
      );
      await pumpEventQueue();
      final order = staleFirst ? [0, 1] : [1, 0];
      for (final i in order) {
        lists[i].complete(ListChatsResponse(chats: [a]));
        await pumpEventQueue();
      }
      expect(d.chats.keys.toSet(), {'a', 'b'});
      expect(fake.subscriptions.last.live, isTrue);
    });
  }

  test('a chat started while the list is on its way stays', () async {
    final list = Completer<ListChatsResponse>();
    final start = Completer<StartChatResponse>();
    final d = Daemon(
      transport: _fake(list: list, start: start),
    );
    addTearDown(d.dispose);
    await pumpEventQueue(); // live: the list is on its way
    final started = d.startChat('/z', 'claude');
    await pumpEventQueue();
    start.complete(StartChatResponse(chatId: 'new'));
    expect(await started, 'new');
    // The list was read before the chat started.
    list.complete(
      ListChatsResponse(
        chats: [Chat(id: 'a', folder: '/x')],
      ),
    );
    await pumpEventQueue();
    expect(d.chats.keys.toSet(), {'a', 'new'});
    expect(d.selectedId, 'new');
  });

  test('chats let go after a reconnect: still only the last six picked '
      'keep their items', () async {
    final ids = [for (var i = 0; i < 10; i++) String.fromCharCode(97 + i)];
    final fake = FakeDaemon([for (final id in ids) Chat(id: id, folder: '/x')])
      ..answer = (input) => switch (input) {
        GetChatRequest(:final chatId) => GetChatResponse(
          items: [Item(id: '$chatId-1', text: 'hi')],
          seq: Int64(1),
        ),
        _ => null,
      };
    final d = Daemon(transport: fake);
    addTearDown(d.dispose);
    await pumpEventQueue(); // live: the chats are listed
    Future<void> pick(String id) async {
      d.select(id);
      await pumpEventQueue();
    }

    for (final id in ids.take(3)) {
      await pick(id);
    }
    fake.down = true; // the link lost
    await pumpEventQueue();
    fake.down = false;
    await d.ping(); // back: unloaded, and only "c" loads again
    await pumpEventQueue();
    expect(d.chats['a']!.loaded, isFalse);
    for (final id in ids.skip(3)) {
      await pick(id);
    }
    final holding = [
      for (final c in d.chats.values)
        if (c.items.isNotEmpty) c.id,
    ];
    expect(holding, ids.skip(4));
  });

  test('a slow start leaves the chat the user went to', () async {
    final start = Completer<StartChatResponse>();
    final d = Daemon(transport: _fake(start: start));
    addTearDown(d.dispose);
    await pumpEventQueue();
    final started = d.startChat('/z', 'claude');
    await pumpEventQueue();
    d.select('a');
    start.complete(StartChatResponse(chatId: 'new'));
    expect(await started, 'new'); // whether it shows or not
    expect(d.selectedId, 'a');
    expect(d.chats.containsKey('new'), isTrue);
  });
}
