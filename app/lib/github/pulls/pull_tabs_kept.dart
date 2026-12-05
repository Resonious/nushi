import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable, listEquals;

import 'package:nushi/changes/diff_places.dart';
import 'package:nushi/chats/chat_looks.dart' show lastOf;
import 'package:nushi/github/pulls/pull_lights.dart' show PullSection;
import 'package:nushi/run_state.dart';
import 'package:nushi/settings/settings.dart';

// Each pull request's tab, the file shown under its Files changed with
// where its diff was read, and the files there opened or folded by hand,
// kept across launches (ADR 0027's amendment of 2026-12-02): an update
// quits the app, and a pull request opens again on the tab, the file and
// the lines it was left on, its files folded as they were. A pull request
// is named by `host owner/name number`.

/// Keeps [section] as the tab of the pull request [key] for the next
/// launch ([pullTabs]): the last changed last, the first past
/// [pullTabsKept] dropped.
void keepPullTab(String key, PullSection section) {
  if (pullTabs.value[key] == section.name) return;
  pullTabs.value = _last({...pullTabs.value}..remove(key), key, section.name);
}

/// The tab the pull request [key] was left on in the last launch.
PullSection? keptPullTab(String key) =>
    PullSection.values.asNameMap()[pullTabs.value[key]];

/// The file shown under a pull request's Files changed, and where its
/// diff was read (null at its start).
@immutable
final class PullFile {
  const new(this.path, [this.diff]);

  final String path;
  final DiffPlace? diff;

  /// The longest path kept.
  static const longest = 1024;

  /// [saved] as `app.json` holds it: `[path]` or `[path, diff]`.
  static PullFile? read(Object? saved) => switch (saved) {
    [final String path, ...final rest]
        when path.isNotEmpty && path.length <= longest && rest.length <= 1 =>
      PullFile(path, rest.isEmpty ? null : DiffPlace.read(rest.first)),
    _ => null,
  };

  List<Object> get json => [path, ?diff?.json];

  @override
  bool operator ==(Object other) =>
      other is PullFile && other.path == path && other.diff == diff;

  @override
  int get hashCode => Object.hash(path, diff);
}

/// The pull requests whose Files changed showed in this run, and the
/// file each showed: what [keepPullFiles] reads the diffs of.
final Map<String, String> _noted = runMap();

/// The pull requests whose diff's place from the last launch was put back.
final Set<String> _back = runSet();

/// The pull request [key]'s Files changed shows [path]: kept at once, its
/// diff's place as the app goes to the back or quits ([keepPullFiles]).
void notePullFile(String key, String? path) {
  if (path == null || path.length > PullFile.longest) return;
  _noted[key] = path;
  if (pullFiles.value[key]?.path == path) return;
  _keep(key, PullFile(path));
}

/// The file the pull request [key]'s Files changed showed in the last
/// launch: its view opens on it while the pull request still has it (the
/// first file else), at the place its diff was read.
String? keptPullFile(String key) {
  final kept = pullFiles.value[key];
  if (kept == null) return null;
  // Its diff's place once a run: later, where it was left in the run.
  if ((kept.diff, _back.add(key)) case (final d?, true)) {
    putBackDiff(key, (path: kept.path, place: d));
  }
  return kept.path;
}

/// Keeps where each pull request's diff shown in this run was read: one
/// save, none when nothing moved.
void keepPullFiles() {
  for (final MapEntry(:key, value: path) in _noted.entries) {
    final at = diffAtOf(key);
    final now = PullFile(path, at?.path == path ? at!.place : null);
    if (pullFiles.value[key] != now) _keep(key, now);
  }
}

void _keep(String key, PullFile file) =>
    pullFiles.value = _last({...pullFiles.value}..remove(key), key, file);

/// [m] with [key] last, and only the last [pullTabsKept].
Map<String, V> _last<V>(Map<String, V> m, String key, V value) {
  final next = {...m, key: value};
  return {
    for (final (i, e) in next.entries.indexed)
      if (i >= next.length - pullTabsKept) e.key: e.value,
  };
}

/// The files of a pull request's Files changed opened or folded by hand:
/// viewed ones opened again ([opened]), others folded ([folded]), each
/// the last changed last. Whether a file is viewed is GitHub's, read
/// afresh: a file in both lists reads as its state then says.
@immutable
final class PullFolds {
  const new({this.opened = const [], this.folded = const []});

  final List<String> opened;
  final List<String> folded;

  /// How many of each a pull request keeps: GitHub lists 300 files at
  /// most.
  static const most = 300;

  /// At most how much of `app.json` every pull request's take, and one's:
  /// past it, its first changed go.
  static const int bytes = 64 << 10;
  static const int oneBytes = 16 << 10;

  bool get isEmpty => opened.isEmpty && folded.isEmpty;

  /// [saved] as `app.json` holds it; null for anything but a map with
  /// some path.
  static PullFolds? read(Object? saved) {
    if (saved is! Map) return null;
    final folds = PullFolds(
      opened: _paths(saved['opened']),
      folded: _paths(saved['folded']),
    );
    return folds.isEmpty ? null : folds;
  }

  static List<String> _paths(Object? v) => switch (v) {
    final List<Object?> l => [
      for (final p in l.skip(l.length > most ? l.length - most : 0))
        if (p is String && p.isNotEmpty && p.length <= PullFile.longest) p,
    ],
    _ => const [],
  };

  Map<String, Object> get json => {
    if (opened.isNotEmpty) 'opened': opened,
    if (folded.isNotEmpty) 'folded': folded,
  };

  @override
  bool operator ==(Object other) =>
      other is PullFolds &&
      listEquals(other.opened, opened) &&
      listEquals(other.folded, folded);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(opened), Object.hashAll(folded));
}

/// The viewed files of the pull request [key] opened again by hand, as
/// kept: the Files tab's own set, which [keepPullFolds] keeps.
Set<String> keptPullOpened(String key) => {...?pullFolds.value[key]?.opened};

/// The files of the pull request [key] folded by hand though not viewed,
/// as kept.
Set<String> keptPullFolded(String key) => {...?pullFolds.value[key]?.folded};

/// Keeps the pull request [key]'s files opened and folded by hand, at
/// once: the last changed last, past [pullTabsKept] or [PullFolds.bytes]
/// the first go; none kept when there are none.
void keepPullFolds(String key, Set<String> opened, Set<String> folded) {
  final o = PullFolds._paths([...opened]);
  final f = PullFolds._paths([...folded]);
  // Each path's JSON at most, as `lastOf` counts the whole.
  int size(List<String> l) => utf8.encode(jsonEncode(l)).length;
  while (size(o) + size(f) > PullFolds.oneBytes) {
    (o.length >= f.length ? o : f).removeAt(0);
  }
  final now = PullFolds(opened: o, folded: f);
  if (pullFolds.value[key] == (now.isEmpty ? null : now)) return;
  final rest = {...pullFolds.value}..remove(key);
  pullFolds.value = lastOf(
    {...rest, if (!now.isEmpty) key: now},
    most: pullTabsKept,
    bytes: PullFolds.bytes,
    json: (f) => f.json,
  );
}
