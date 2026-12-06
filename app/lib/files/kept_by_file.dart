import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/chat_looks.dart' show lastOf;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/settings/settings.dart';

// What the Files pane's kept state of each file (`file_places.dart`'s
// places, `file_folds.dart`'s folds) shares: each chat's tracker, made as
// first asked for; what a tab closing drops; and the one save, as the app
// goes to the back or quits, of every chat's open and kept tabs' state.
// How each kind reads, writes and tells its state stays in its own file.

/// One chat's tracker of a kind of state kept for each file in its Files
/// pane, by the file's name in the chat's folder.
abstract base class ChatKept<T extends Object> {
  new(this.chat);

  final ChatState chat;

  /// [path]'s name in the chat's folder, as `fileTabs` names its tabs.
  String name(String path) => relativeIn(chat.folder, path);

  /// The file named [n]'s state to save; null when it's not worth keeping.
  T? saving(String n);

  /// The chat's tabs changed, [open] those now open, by name: what's held
  /// of any other file goes.
  void closed(Set<String> open);
}

/// A kind of state kept for each file of a chat's Files pane across
/// launches, in [pref] by chat id, then by the file's name: each chat's
/// tracker, a tab closing dropping its file's state from what's saved, and
/// [keep] saving the state of every chat's open and kept tabs.
final class KeptByFile<T extends Object, C extends ChatKept<T>> {
  /// [make] makes a chat's tracker; [name] is its `Expando`'s. [keep]
  /// keeps at most [mostChats] chats, the last changed, in [bytes] of JSON
  /// ([json] a chat's); [mostFiles] files a chat, when given; [fit] cuts a
  /// chat's state to its own bounds; [same] tells a file's state unchanged.
  new(
    this.pref,
    C Function(ChatState chat) make, {
    required String name,
    required this.mostChats,
    required this.bytes,
    required this.json,
    this.mostFiles,
    this.fit,
    bool Function(T a, T b)? same,
  }) : _make = make,
       _byChat = Expando(name),
       _sameState = same ?? _equal;

  final Pref<Map<String, Map<String, T>>> pref;
  final C Function(ChatState chat) _make;
  final Expando<C> _byChat;
  final int mostChats;
  final int bytes;
  final Object? Function(Map<String, T> files) json;
  final int? mostFiles;
  final Map<String, T> Function(Map<String, T> files)? fit;
  final bool Function(T a, T b) _sameState;

  static bool _equal(Object a, Object b) => a == b;

  /// [chat]'s tracker, made as first asked for.
  C of(ChatState chat) {
    if (_byChat[chat] case final kept?) return kept;
    final kept = _byChat[chat] = _make(chat);
    chat.files.tabs.addListener(() => _closed(kept));
    return kept;
  }

  /// A tab of [kept]'s chat closed: its file's state goes, there and from
  /// what's saved, unless the tab is among those kept from the last launch
  /// and not yet back.
  void _closed(C kept) {
    final chat = kept.chat;
    final open = {for (final f in chat.files.tabs.value) kept.name(f.path)};
    kept.closed(open);
    final saved = pref.value[chat.id];
    final wasKept = fileTabsKept.value[chat.id]?.tabs ?? const <String>[];
    if (saved == null) return;
    final gone = [
      for (final n in saved.keys)
        if (!open.contains(n) && !wasKept.contains(n)) n,
    ];
    if (gone.isEmpty) return;
    final rest = {...saved}..removeWhere((n, _) => gone.contains(n));
    pref.value = {...pref.value, chat.id: rest}
      ..removeWhere((_, files) => files.isEmpty);
  }

  /// Saves the state of every chat's open tabs, and of those kept but not
  /// yet back, within the bounds; one save, and none when nothing changed.
  /// The phone keeps none.
  void keep(Daemon d) {
    if (d.remote) return;
    final was = pref.value;
    final changed = <String, Map<String, T>?>{};
    final most = mostFiles;
    for (final chat in d.chats.values) {
      final kept = _byChat[chat];
      if (kept == null) continue;
      final names = {
        for (final f in chat.files.tabs.value) kept.name(f.path),
        ...?fileTabsKept.value[chat.id]?.tabs,
      };
      final all = {
        for (final n in most == null ? names : names.take(most))
          n: ?kept.saving(n),
      };
      final now = fit?.call(all) ?? all;
      if (!_same(now, was[chat.id] ?? const {})) {
        changed[chat.id] = now.isEmpty ? null : now;
      }
    }
    if (changed.isEmpty) return;
    pref.value = lastOf(
      {
        for (final MapEntry(:key, :value) in was.entries)
          if (!changed.containsKey(key)) key: value,
        for (final MapEntry(:key, :value) in changed.entries) key: ?value,
      },
      most: mostChats,
      bytes: bytes,
      json: json,
    );
  }

  bool _same(Map<String, T> a, Map<String, T> b) =>
      a.length == b.length &&
      a.entries.every(
        (e) => switch (b[e.key]) {
          final s? => _sameState(e.value, s),
          null => false,
        },
      );
}
