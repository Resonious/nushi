part of 'daemon.dart';

/// Side chats: forks of a chat, opened beside it, not in the chats' list.
extension DaemonSides on Daemon {
  /// Opens [chat]'s side chat (a fork of it, ForkChat; one at a time),
  /// unless it has one or one is on its way.
  Future<void> openSide(ChatState chat) async {
    if (chat.side.value != null || chat.forking.value) return;
    chat.forking.value = true;
    try {
      final resp = await client.forkChat(ForkChatRequest(chatId: chat.id));
      _showSide(chat, resp.chatId);
    } finally {
      chat.forking.value = false;
    }
  }

  /// Ends [chat]'s side chat, if it has one.
  void closeSide(ChatState chat) {
    final side = chat.side.value;
    if (side == null) return;
    chat.side.value = null;
    client.closeSideChat(CloseSideChatRequest(chatId: side.id)).ignore();
  }

  /// Ends [chat]'s side chat as its × does (ArchiveSideChat, ADR 0115):
  /// the daemon archives one with messages, and this returns the archived
  /// chat's id; '' when it kept nothing (it was empty, or already gone).
  Future<String> archiveSide(ChatState chat) async {
    final side = chat.side.value;
    if (side == null) return '';
    final r = await client.archiveSideChat(
      ArchiveSideChatRequest(chatId: side.id),
    );
    if (chat.side.value == side) chat.side.value = null;
    _changed();
    return r.chatId;
  }

  /// Undoes [archiveSide] (RestoreSideChat): the archived chat [archived]
  /// is [chat]'s side chat again, shown beside it, what was written in
  /// [was]'s box in its own.
  Future<void> restoreSide(
    ChatState chat,
    String archived, {
    ChatState? was,
  }) async {
    final r = await client.restoreSideChat(
      RestoreSideChatRequest(chatId: archived),
    );
    _showSide(chat, r.chatId, was: was);
    _changed();
  }

  /// Shows the side chat [id] beside [chat], loading it, with what was
  /// written in [was]'s box in its own.
  void _showSide(ChatState chat, String id, {ChatState? was}) {
    final side = ChatState(id, chat.folder)..agent = chat.agent;
    if (was != null) side.draft.takeFrom(was.draft);
    unawaited(_load(side));
    chat.sideHidden.value = false;
    chat.side.value = side;
  }

  /// Applies [e] to [side]; a turn that ends while it's hidden is unseen
  /// (its chip's dot) until it shows again.
  void _applySide(ChatState side, EventsResponse e) {
    final was = side.busy;
    side.apply(e);
    if (was &&
        !side.busy &&
        chats.values.any((c) => c.side.value == side && c.sideHidden.value)) {
      side.done = true;
    }
  }

  /// A side chat the daemon ended (its chat reloaded, moved or archived,
  /// or its agent quit).
  void _sideGone(ChatState side) {
    for (final chat in chats.values) {
      if (chat.side.value == side) chat.side.value = null;
    }
    _changed();
  }
}
