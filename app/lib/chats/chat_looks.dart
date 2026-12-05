import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable, listEquals;

import 'package:nushi/changes/changes_place.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/kept_scrolls.dart' show keepScrolls;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/files/folder_tree.dart'
    show folderTreeMade, folderTreeOf, foldersOf;
import 'package:nushi/github/pulls/pull_tabs_kept.dart' show keepPullFiles;
import 'package:nushi/preview/preview_entry.dart' show BrowserTab;
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/scroll_anchor.dart';

// Each chat as it was left, kept across launches (ADR 0027's amendment of
// 2026-12-02): an update quits the app and opens the new one at once, and
// a chat comes back on its tab, with its panes, its terminal tab, the
// Changes view (its part in `changes_place.dart`), the Files tree's open
// folders and selected row, the side pane expanded over it and where its
// transcript was read.

/// What [chatLooks] keeps of a chat that isn't as a chat opens at first.
/// Every list is bounded, so `app.json` stays small.
@immutable
final class ChatLook {
  const new({
    this.tab = ChatTab.chat,
    this.pane,
    this.sideHidden = false,
    this.browser = const [],
    this.browserAt = -1,
    this.terminal,
    this.changes,
    this.folders = const [],
    this.row,
    this.anchor,
    this.cover,
    this.step,
  });

  /// Its tab: Chat, Changes or Pull request.
  final ChatTab tab;

  /// The subagent's, command's or workflow's pane open, by its call's id.
  final String? pane;

  /// Whether its side chat's pane was hidden.
  final bool sideHidden;

  /// Its browser tabs' addresses in order, and the one the pane showed
  /// (-1: the pane was closed, its tabs kept).
  final List<String> browser;
  final int browserAt;

  /// The terminal its panel showed, by id.
  final String? terminal;

  /// Its Changes view: the file, the commits picked, the related
  /// worktree shown and where the diff was read.
  final ChangesPlace? changes;

  /// The Files tree's open folders.
  final List<String> folders;

  /// The Files tree's selected row, by path (the tree's, not a filter's:
  /// what's typed isn't kept).
  final String? row;

  /// Where its transcript was read, scrolled up (ADR 0154); null at its
  /// end, following it.
  final ScrollAnchor? anchor;

  /// The side pane expanded over the chat (ADR 0094): `filesPane` or
  /// `browser`.
  final String? cover;

  /// The agent whose steps its workflow's pane showed, by id.
  final String? step;

  /// How many chats' looks are kept, the last changed, and at most how
  /// much of `app.json` they take.
  static const chats = 50;
  static const int bytes = 64 << 10;

  /// How many browser tabs and open folders a chat keeps, and the longest
  /// address or path kept.
  static const tabs = 10;
  static const mostFolders = 50;
  static const longest = 1024;

  /// Whether it's as a chat opens at first: nothing to keep.
  bool get isEmpty => this == const ChatLook();

  /// [saved] as `app.json` holds it; null for anything but a map.
  static ChatLook? read(Object? saved) {
    if (saved is! Map) return null;
    final browser = _strings(saved['browser'], tabs);
    final at = saved['browserAt'];
    return ChatLook(
      tab: ChatTab.values.asNameMap()[saved['tab']] ?? ChatTab.chat,
      pane: _string(saved['pane']),
      sideHidden: saved['sideHidden'] == true,
      browser: browser,
      browserAt: at is int && at >= 0 && at < browser.length ? at : -1,
      terminal: _string(saved['terminal']),
      changes:
          ChangesPlace.read(saved['changes']) ??
          // As a beta kept it: the file alone.
          switch (_string(saved['changesFile'])) {
            final f? => ChangesPlace(file: f),
            null => null,
          },
      folders: _strings(saved['folders'], mostFolders),
      row: _string(saved['row']),
      anchor: ScrollAnchor.read(saved['anchor']),
      cover: switch (saved['cover']) {
        final String c when c == 'filesPane' || c == 'browser' => c,
        _ => null,
      },
      step: _string(saved['step']),
    );
  }

  Map<String, Object?> get json => {
    if (tab != ChatTab.chat) 'tab': tab.name,
    'pane': ?pane,
    if (sideHidden) 'sideHidden': true,
    if (browser.isNotEmpty) 'browser': browser,
    if (browserAt >= 0) 'browserAt': browserAt,
    'terminal': ?terminal,
    if (changes case final c?) 'changes': c.json,
    if (folders.isNotEmpty) 'folders': folders,
    'row': ?row,
    if (anchor case final a?) 'anchor': a.json,
    'cover': ?cover,
    'step': ?step,
  };

  static String? _string(Object? v) =>
      v is String && v.isNotEmpty && v.length <= longest ? v : null;

  static List<String> _strings(Object? v, int most) => [
    if (v is List)
      for (final s in v.take(most))
        if (s is String && s.length <= longest) s,
  ];

  @override
  bool operator ==(Object other) =>
      other is ChatLook &&
      other.tab == tab &&
      other.pane == pane &&
      other.sideHidden == sideHidden &&
      listEquals(other.browser, browser) &&
      other.browserAt == browserAt &&
      other.terminal == terminal &&
      other.changes == changes &&
      listEquals(other.folders, folders) &&
      other.row == row &&
      other.anchor == anchor &&
      other.cover == cover &&
      other.step == step;

  @override
  int get hashCode => Object.hash(
    tab,
    pane,
    sideHidden,
    Object.hashAll(browser),
    browserAt,
    terminal,
    changes,
    Object.hashAll(folders),
    row,
    anchor,
    cover,
    step,
  );
}

/// The chats whose look was put back ([putBackLook]): only those are kept
/// from then on, so one not listed yet keeps what was kept for it.
final _back = Expando<bool>('look put back');

/// The side pane each chat's area expanded as the app last quit, until its
/// area takes it ([keptCover]).
final _cover = Expando<String>('cover to put back');

/// The side pane [chat]'s area opens expanded over it: the one kept from
/// the last launch, once, while [shows] says it shows beside the chat.
String? keptCover(ChatState chat, bool Function(String) shows) {
  final name = _cover[chat];
  _cover[chat] = null;
  return name != null && shows(name) ? name : null;
}

/// The agent whose steps each chat's workflow pane shows, with the pane's
/// call id: the pane notes it ([noteStep]) and opens on it ([keptStep]).
final _step = Expando<(String, String)>('workflow step');

/// The agent whose steps the workflow pane of call [pane] opens on.
String? keptStep(ChatState chat, String pane) => switch (_step[chat]) {
  (final p, final agent) when p == pane => agent,
  _ => null,
};

/// The workflow pane of call [pane] shows [agent]'s steps, or its tree.
void noteStep(ChatState chat, String pane, String? agent) =>
    _step[chat] = agent == null ? null : (pane, agent);

/// A task's pane waiting for its chat to load, to open if its call is
/// there.
final _pendingPane = Expando<String>('pane to put back');

/// Puts back what was kept of [chat] from the last launch, once, as the
/// daemon first lists it; the Mac's only. Its task's pane opens once the
/// chat has loaded, if the call is still there; a terminal gone leaves
/// the panel on its last, as the panel does.
void putBackLook(Daemon d, ChatState chat) {
  if (d.remote || (_back[chat] ?? false)) return;
  _back[chat] = true;
  final look = chatLooks.value[chat.id];
  if (look == null) return;
  chat
    ..tab.value = look.tab
    ..sideHidden.value = look.sideHidden;
  if (look.browser.isNotEmpty && chat.browser.tabs.value.isEmpty) {
    final tabs = [for (final a in look.browser) BrowserTab(a)];
    chat.browser.tabs.value = tabs;
    if (look.browserAt >= 0) chat.browser.showTab(tabs[look.browserAt]);
  }
  if (look.terminal case final id?) d.terminals.active[chat.id] ??= id;
  if (look.changes case final c?) putBackChanges(chat, c);
  if (look.folders.isNotEmpty) folderTreeOf(chat).open.addAll(look.folders);
  if (look.row case final row?) _putBackRow(chat, row);
  _cover[chat] = look.cover;
  if ((look.pane, look.step) case (final p?, final s?)) _step[chat] = (p, s);
  if (look.anchor case final a?) {
    keptAnchor[chat] ??= a;
    // Its first load asks for as many as it had, so the item is there.
    chat.keptItems = a.items;
  }
  if (look.pane case final id?) {
    _pendingPane[chat] = id;
    void loaded() {
      if (!chat.loaded) return;
      chat.removeListener(loaded);
      if (_pendingPane[chat] != id) return;
      _pendingPane[chat] = null;
      if (chat.pane.value == null && chat.items.any((it) => it.id == id)) {
        chat.pane.value = id;
      }
    }

    chat.addListener(loaded);
    loaded();
  }
}

/// Puts the Files tree's keys back on [row]; when every folder above it
/// is open, the tree scrolls to it as it shows, and one gone since leaves
/// the keys on the deepest folder above it that shows, as a reveal does.
void _putBackRow(ChatState chat, String row) {
  final tree = folderTreeOf(chat)..selected = row;
  if (foldersOf([row]).every(tree.open.contains)) tree.revealing = row;
}

/// [chat]'s look as it stands.
ChatLook lookOf(Daemon d, ChatState chat) {
  final tabs = chat.browser.tabs.value;
  final shown = chat.browser.shown.value;
  final kept = [
    for (final t in tabs.take(ChatLook.tabs))
      if (t.address.value.length <= ChatLook.longest) t,
  ];
  return ChatLook(
    tab: chat.tab.value,
    pane: chat.pane.value ?? _pendingPane[chat],
    sideHidden: chat.sideHidden.value,
    browser: [for (final t in kept) t.address.value],
    browserAt: shown == null ? -1 : kept.indexOf(shown),
    terminal: d.terminals.active[chat.id],
    changes: changesOf(chat),
    folders: [
      ...?folderTreeMade(chat)?.open
          .where((f) => f.isNotEmpty && f.length <= ChatLook.longest),
    ].take(ChatLook.mostFolders).toList(),
    row: switch (folderTreeMade(chat)?.selected) {
      final s? when s.isNotEmpty && s.length <= ChatLook.longest => s,
      _ => null,
    },
    anchor: anchorOf(chat),
    cover: chat.covered ?? _cover[chat],
    step: switch (chat.pane.value ?? _pendingPane[chat]) {
      final pane? => keptStep(chat, pane),
      null => null,
    },
  );
}

/// Keeps every listed chat's look in [chatLooks] (the app going to the
/// back or quitting): one save, and none when nothing changed. A chat
/// whose look changed goes last; past [ChatLook.chats] the first go.
void keepLooks(Daemon d) {
  if (d.remote) return;
  keepPullFiles(); // and where each pull request's diff was read
  keepScrolls(); // and where the pages showing were scrolled
  final was = chatLooks.value;
  final changed = <String, ChatLook?>{};
  for (final chat in d.chats.values) {
    if (!(_back[chat] ?? false)) continue;
    final look = lookOf(d, chat);
    final now = look.isEmpty ? null : look;
    if (was[chat.id] != now) changed[chat.id] = now;
  }
  if (changed.isEmpty) return;
  final next = {
    for (final MapEntry(:key, :value) in was.entries)
      if (!changed.containsKey(key)) key: value,
    for (final MapEntry(:key, :value) in changed.entries) key: ?value,
  };
  chatLooks.value = lastOf(
    next,
    most: ChatLook.chats,
    bytes: ChatLook.bytes,
    json: (l) => l.json,
  );
}

/// The last entries of [m] (the last changed), at most [most] of them and
/// at most [bytes] of JSON: what a per-chat pref keeps, so `app.json`
/// stays small whatever is in it.
Map<String, V> lastOf<V extends Object>(
  Map<String, V> m, {
  required int most,
  required int bytes,
  Object? Function(V)? json,
}) {
  final kept = <MapEntry<String, V>>[];
  var size = 0;
  for (final e in m.entries.toList().reversed.take(most)) {
    size += utf8
        .encode(jsonEncode({e.key: json?.call(e.value) ?? e.value}))
        .length;
    if (size > bytes) break;
    kept.add(e);
  }
  return Map.fromEntries(kept.reversed);
}
