part of 'daemon.dart';

/// The side chat each chat's status last named (API 161's
/// `ChatStatus.side_chat`), "" for none.
final _sideNamed = Expando<String>('side chat named');

/// A side chat that comes back: the daemon keeps a chat's open side chat
/// across an app that quits and its own restart (ADR 0027's amendment of
/// 2026-12-02), and names it in the chat's status. The Mac's app shows the
/// one it names as an opened one shows, once the status names a new one:
/// after a relaunch, as the chats are listed; after the daemon's restart,
/// once the chat has reopened and its side chat with it. Shown or hidden
/// as it was left (the chat's look), with what was in its box (the
/// chat's draft, which a new side chat takes back while its box is
/// empty). The phone shows no side chats, and an older daemon names none.
extension DaemonSideBack on Daemon {
  /// Takes chat [chat]'s status [s] (an event's, or its row in the list).
  void _sideBack(ChatState chat, ChatStatus s) {
    if (remote) return;
    final id = s.sideChat;
    final was = _sideNamed[chat];
    _sideNamed[chat] = id;
    // The same name again is one the app has shown, or closed since (a
    // status that left before its × was taken); one on its way (Fork's
    // answer, or Undo's) is that call's.
    if (id.isEmpty || id == was || chat.forking.value) return;
    if (chat.side.value != null) return; // the app shows one already
    final side = ChatState(id, chat.folder)..agent = chat.agent;
    chat.side.value = side;
    unawaited(_load(side));
    _changed();
  }
}
