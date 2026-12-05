import 'package:flutter/foundation.dart' show immutable, listEquals;

import 'package:nushi/chats/chat_files.dart' show folderThere;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/window/visits.dart';

// Where the window was, kept across launches (ADR 0027's amendment of
// 2026-12-02): an update quits the app and opens the new one at once, and
// it comes back on the chat, view and Settings page it was on (with the
// folder MCP servers and Skills showed), with Back and Forward as they
// were.

/// What [whereYouWere] keeps: the chat picked ([chat]; the one behind
/// Jira or GitHub too), the view in the chat's place, the Settings page
/// open over it, and the places visited for Back and Forward with where
/// they're at (the last [most]).
@immutable
final class Where {
  const new({
    this.chat,
    this.view = const ChatPlace(),
    this.settings,
    this.visits = const [],
    this.at = -1,
    this.mcpFolder,
    this.skillsFolder,
    this.skillsAgent,
  });

  final String? chat;
  final Place view;
  final SettingsSection? settings;
  final List<Visit> visits;
  final int at;

  /// The folders Settings › MCP servers and Skills show, when one was
  /// picked, and the agent whose skills show.
  final String? mcpFolder;
  final String? skillsFolder;
  final String? skillsAgent;

  /// The longest folder or agent kept.
  static const longest = 4096;

  /// How many visits are kept: Back goes this far after a relaunch.
  static const most = 50;

  /// [saved] as `app.json` holds it; null for anything else.
  static Where? read(Object? saved) {
    if (saved is! Map) return null;
    final visits = <Visit>[
      if (saved['visits'] case final List<Object?> list)
        for (final v in list) ?_visit(v),
    ];
    final at = saved['at'];
    return Where(
      chat: switch (saved['chat']) {
        final String id when id.isNotEmpty => id,
        _ => null,
      },
      view: _place(saved['view']) ?? const ChatPlace(),
      settings: SettingsSection.values.asNameMap()[saved['settings']],
      visits: visits,
      at: at is int && at >= 0 && at < visits.length ? at : visits.length - 1,
      mcpFolder: _string(saved['mcpFolder']),
      skillsFolder: _string(saved['skillsFolder']),
      skillsAgent: _string(saved['skillsAgent']),
    );
  }

  static String? _string(Object? v) =>
      v is String && v.isNotEmpty && v.length <= longest ? v : null;

  /// What `app.json` keeps of it: a visit is its chat's id, or `#jira`
  /// or `#github`.
  Map<String, Object?> get json => {
    'chat': ?chat,
    'view': ?_name(view),
    if (settings case final s?) 'settings': s.name,
    if (visits.isNotEmpty) ...{
      'visits': [for (final v in visits) v.chat ?? '#${_name(v.place)}'],
      'at': at,
    },
    'mcpFolder': ?mcpFolder,
    'skillsFolder': ?skillsFolder,
    'skillsAgent': ?skillsAgent,
  };

  /// The chats it names.
  Iterable<String> get chats => {?chat, for (final v in visits) ?v.chat};

  /// Itself without the chats [gone] (deleted): their visits dropped, and
  /// where they're at the visit it was, or the one before it left.
  Where without(Set<String> gone) {
    final left = <Visit>[];
    var at = -1;
    for (final (i, v) in visits.indexed) {
      if (gone.contains(v.chat)) continue;
      left.add(v);
      if (i <= this.at) at = left.length - 1;
    }
    return Where(
      chat: gone.contains(chat) ? null : chat,
      view: view,
      settings: settings,
      visits: left,
      at: left.isEmpty ? -1 : at.clamp(0, left.length - 1),
      mcpFolder: mcpFolder,
      skillsFolder: skillsFolder,
      skillsAgent: skillsAgent,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Where &&
      other.chat == chat &&
      other.view == view &&
      other.settings == settings &&
      other.at == at &&
      other.mcpFolder == mcpFolder &&
      other.skillsFolder == skillsFolder &&
      other.skillsAgent == skillsAgent &&
      listEquals(other.visits, visits);

  @override
  int get hashCode => Object.hash(chat, view, settings, at, visits.length);

  static Visit? _visit(Object? saved) => switch (saved) {
    final String s when s.startsWith('#') => switch (_place(s.substring(1))) {
      final place? => Visit(place),
      null => null,
    },
    final String id when id.isNotEmpty => Visit(const ChatPlace(), chat: id),
    _ => null,
  };

  static Place? _place(Object? name) => switch (name) {
    'jira' => const JiraPlace(),
    'github' => const GitHubPlace(),
    _ => null,
  };

  static String? _name(Place place) => switch (place) {
    JiraPlace() => 'jira',
    GitHubPlace() => 'github',
    ChatPlace() => null,
  };
}

/// Whether a daemon's place was put back (or found taken) at its first list of
/// the chats: until then, what shows isn't noted, so the launch's empty
/// window doesn't save over where the last one was.
final _settled = Expando<bool>();

/// What [noteWhere] saw last, by daemon, so a notify that changed none of
/// it costs a comparison.
final _seen =
    Expando<
      (String?, Type, SettingsSection?, int, String?, String?, String?)
    >();

/// Notes where [d]'s window is in [whereYouWere], when it changed: each
/// time it notifies, once its place was put back. The Mac's only.
void noteWhere(Daemon d) {
  if (d.remote || !(_settled[d] ?? false)) return;
  final key = (
    d.selectedId,
    d.place.runtimeType,
    d.settingsOpen?.section,
    d.visits.revision,
    d.mcpFolder,
    d.skillsFolder,
    d.skillsAgent,
  );
  if (_seen[d] == key) return;
  _seen[d] = key;
  final visits = d.visits.list;
  final from = visits.length > Where.most ? visits.length - Where.most : 0;
  final now = Where(
    chat: d.selectedId,
    view: d.place,
    settings: d.settingsOpen?.section,
    visits: visits.sublist(from),
    at: d.visits.at - from,
    mcpFolder: _short(d.mcpFolder),
    skillsFolder: _short(d.skillsFolder),
    skillsAgent: _short(d.skillsAgent),
    // A chat deleted stays in Back's memory, passed over; it isn't kept.
  ).without({for (final v in visits) ?v.chat}.difference(d.chats.keys.toSet()));
  if (whereYouWere.value != now) whereYouWere.value = now;
}

/// Puts back where the window was when the app last quit, once, as [d]
/// first lists the chats: unless something was picked meanwhile. Only a
/// chat that is still there and not archived comes back; one gone falls
/// back to the nearest place before it in the visits that still is, then
/// after it, else nothing is picked, as at a first launch. The chat is
/// picked as by hand ([DaemonOpen.select]): it shows its kept copy at
/// once, and reopens only as a picked one would.
void restoreWhere(Daemon d) {
  if (d.remote || (_settled[d] ?? false)) return;
  _settled[d] = true;
  final kept = whereYouWere.value;
  final untouched =
      d.selectedId == null &&
      d.place is ChatPlace &&
      d.settingsOpen == null &&
      d.trustAsk == null;
  if (kept == null || !untouched) return;
  bool live(Visit v) => switch (v.chat) {
    null => true,
    final id => d.chats[id]?.archived == false,
  };
  d.visits.restore(kept.visits, kept.at);
  final here = Visit(
    kept.view,
    chat: kept.view is ChatPlace ? kept.chat : null,
  );
  final to = live(here) && (here.chat != null || kept.view is! ChatPlace)
      ? here
      : _nearest(kept, live);
  // The chat behind Jira or GitHub, when it's still there.
  final behind = kept.view is ChatPlace ? to?.chat : kept.chat;
  if (behind != null && live(Visit(const ChatPlace(), chat: behind))) {
    d.select(behind);
  }
  if (to case Visit(chat: null, :final place)) d.go(place);
  // Settings' folders, while they're there: else the chat's, as at first.
  bool there(String? f) => f != null && folderThere(f);
  if (there(kept.mcpFolder)) d.mcpFolder ??= kept.mcpFolder;
  if (there(kept.skillsFolder)) d.skillsFolder ??= kept.skillsFolder;
  d.skillsAgent ??= kept.skillsAgent;
  if (kept.settings case final section?) d.openSettings(section: section);
}

String? _short(String? s) => s != null && s.length <= Where.longest ? s : null;

/// The live visit nearest [kept]'s place: before it first, then after.
Visit? _nearest(Where kept, bool Function(Visit) live) {
  final v = kept.visits;
  for (var i = kept.at - 1; i >= 0; i--) {
    if (live(v[i])) return v[i];
  }
  for (var i = kept.at + 1; i < v.length; i++) {
    if (live(v[i])) return v[i];
  }
  return null;
}
