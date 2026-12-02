part of 'daemon.dart';

/// The chat that's open: picking it, and loading, reloading and letting go
/// of chats' items.
extension DaemonOpen on Daemon {
  /// Fetches a chat's snapshot; its events have been held since `loading`.
  Future<void> _load(ChatState chat, [int tries = 0]) async {
    if (chat.loaded || chat.loading) return;
    chat
      ..loading = true
      ..stale = () => _reload(chat);
    final load = ++chat.loads;
    if (!remote) {
      chat.related.client = client;
      unawaited(chat.related.read());
    }
    try {
      // The recent part first, older pages on scrolling up (DaemonPages):
      // a long chat opens fast, on a slow link too. Taken again (the
      // daemon restarted, the link came back, or it was let go scrolled
      // up), as much as it had, so what shows, or its place, stays.
      final had = max(chat.items.length, chat.keptItems);
      final snapshot = await client.getChat(
        GetChatRequest(
          chatId: chat.id,
          recent: max(pageItems, had),
          // Larger images come on their own, fetched as they show (ADR
          // 0099): a chat of screenshots isn't held whole.
          imageRefs: true,
        ),
      );
      if (load == chat.loads) {
        chat
          ..load(snapshot, written: daemonApi >= olderWrittenApi)
          // Taken back once: a later reload asks only for what then shows.
          ..keptItems = 0;
      }
    } on Object catch (e) {
      if (load != chat.loads) return; // a newer load has it now
      chat.unload();
      // A side chat the daemon has no more (it restarted) ends; any other
      // failure leaves it open, its draft with it.
      if (e is connect.ConnectException &&
          e.code == connect.Code.notFound &&
          sideOf(chat.id) == chat) {
        return _sideGone(chat);
      }
      // Tried again, and again once the link is back; the Mac's box says
      // why meanwhile, the phone says it's trying again.
      chat.loadError = errorText(e);
      _retryLoad(chat, tries);
      _changed();
    }
  }

  /// Takes a fresh snapshot of [chat] (an event reached past what the phone
  /// has of it).
  void _reload(ChatState chat) {
    if (!chat.loaded) return;
    chat.unload();
    unawaited(_load(chat));
  }

  /// Tries a failed load again while the chat shows (the chat picked, or
  /// an open side chat) and the daemon answers: 2 s, then twice as long
  /// each time, up to 30 s. Each chat has its own wait, so a side chat's
  /// doesn't put off its chat's.
  void _retryLoad(ChatState chat, [int tries = 0]) {
    final wait = Duration(seconds: [2, 4, 8, 16, 30][min(tries, 4)]);
    _loadRetries[chat.id]?.cancel();
    _loadRetries[chat.id] = Timer(wait, () {
      _loadRetries.remove(chat.id);
      final shows =
          chats[chat.id] == chat && chat.id == selectedId ||
          sideOf(chat.id) == chat;
      if (chat.loaded || !shows) return;
      if (!connected) return _retryLoad(chat, tries + 1); // relinking
      unawaited(_load(chat, tries + 1)); // which comes back here if it fails
    });
  }

  void select(String chatId) {
    _leaveTrust();
    selectedId = chatId;
    chatOpened.value = {
      ...chatOpened.value,
      chatId: DateTime.now().millisecondsSinceEpoch,
    };
    place = const ChatPlace();
    settingsOpen = null; // picking a chat leaves Settings (ADR 0087)
    final chat = chats[chatId];
    if (chat != null) unawaited(_load(chat));
    _letGo();
    shown();
    _changed();
  }

  /// Lets the items of chats not among the last [Daemon.keptChats] picked
  /// go; each loads again when opened. A chat unloaded by a reconnect
  /// still holds its items, so it goes by what it holds.
  void _letGo() {
    if (selectedId case final id?) {
      _picked
        ..remove(id)
        ..add(id);
    }
    if (_picked.length > Daemon.keptChats) _picked.removeAt(0);
    for (final c in chats.values) {
      if ((c.loaded || c.items.isNotEmpty) && !_picked.contains(c.id)) {
        c.letGo();
      }
    }
  }

  /// The selected chat is shown: picked, or the app came to the front. A
  /// chat whose agent should run but doesn't reopens, and one whose reopen
  /// failed tries again, once a show (the daemon's ReopenChat). A sleeping
  /// one stays asleep.
  void shown() {
    // Unasked: how it goes shows in the chat.
    if (selected case final chat? when !chat.archived) reopen(chat).ignore();
  }

  /// ReopenChat for [chat] (Try again); how it goes shows in the chat,
  /// and a call that fails is its caller's to show (ADR 0153).
  Future<void> reopen(ChatState chat) =>
      client.reopenChat(ReopenChatRequest(chatId: chat.id));
}
