import 'package:flutter/foundation.dart' show immutable;

import 'package:nushi/changes/diff_places.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show Commit;

// Where a chat's Changes view was, kept across launches with the chat's
// look (`chat_looks.dart`; ADR 0027's amendment of 2026-12-02): the file
// shown, the commits picked in Commits, the related worktree shown (ADR
// 0081) and its scope, and where the file's diff was read. The view says
// what it shows in one line ([noteChanges]) and takes what was kept in
// another ([openChanges]); the rest lives here.

/// What a chat's Changes view showed. Each part null when it was as the
/// view opens anyway.
@immutable
final class ChangesPlace {
  const new({
    this.file,
    this.first,
    this.last,
    this.worktree,
    this.worktreeScope,
    this.diff,
  });

  /// The file shown.
  final String? file;

  /// The commits picked in Commits (hashes; a click and a shift-click):
  /// none when the newest alone was, as the view picks it anyway.
  final String? first;
  final String? last;

  /// The related worktree shown, by its record's key, once its diff was
  /// read (a click asked for it), and the scope it was shown in. One shown
  /// unread isn't kept: only a click reads one first (ADR 0081).
  final String? worktree;
  final String? worktreeScope;

  /// Where the file's diff was read; null at its start.
  final DiffPlace? diff;

  /// The longest path, hash or key kept.
  static const longest = 1024;

  bool get isEmpty => this == const ChangesPlace();

  /// [saved] as `app.json` holds it; null for anything but a map.
  static ChangesPlace? read(Object? saved) {
    if (saved is! Map) return null;
    String? s(String k) => switch (saved[k]) {
      final String v when v.isNotEmpty && v.length <= longest => v,
      _ => null,
    };
    final file = s('file');
    return ChangesPlace(
      file: file,
      first: s('first'),
      last: s('last'),
      worktree: s('worktree'),
      worktreeScope: s('worktreeScope'),
      diff: file == null ? null : DiffPlace.read(saved['diff']),
    );
  }

  Map<String, Object?> get json => {
    'file': ?file,
    'first': ?first,
    'last': ?last,
    'worktree': ?worktree,
    'worktreeScope': ?worktreeScope,
    if (diff case final d?) 'diff': d.json,
  };

  @override
  bool operator ==(Object other) =>
      other is ChangesPlace &&
      other.file == file &&
      other.first == first &&
      other.last == last &&
      other.worktree == worktree &&
      other.worktreeScope == worktreeScope &&
      other.diff == diff;

  @override
  int get hashCode =>
      Object.hash(file, first, last, worktree, worktreeScope, diff);
}

/// What each chat's Changes view showed last, in this run or the last:
/// its next view opens on it while it's still there. The last part is the
/// related worktree whose read it showed.
final _shown = Expando<(String?, String?, String?, String?)>('changes shown');

/// [chat]'s Changes view shows [file], with [first] and [last] picked of
/// [commits], and what it read of the related worktree of key [read]: its
/// next view, after a relaunch too, opens on them.
void noteChanges(
  ChatState chat,
  String? file,
  List<Commit> commits,
  String? first,
  String? last, {
  String? read,
}) {
  final newest = last == null && first == commits.firstOrNull?.hash;
  _shown[chat] = (file, newest ? null : first, newest ? null : last, read);
}

/// What [chat]'s Changes view opens on: [now], what it has already (a
/// link's file or commit, a related worktree's read), else what was shown
/// last. A file or commit gone since falls back as the view's own does
/// (the scope's first file, the newest commit).
(String?, String?, String?) openChanges(
  ChatState chat,
  (String?, String?, String?) now,
) {
  final (file, first, last) = now;
  final (keptFile, keptFirst, keptLast, _) =
      _shown[chat] ?? (null, null, null, null);
  return (
    file ?? keptFile,
    first ?? keptFirst,
    first == null ? keptLast : last,
  );
}

/// [chat]'s Changes view as it stands, for its look.
ChangesPlace? changesOf(ChatState chat) {
  final (file, first, last, read) = _shown[chat] ?? (null, null, null, null);
  final at = diffAtOf(chat);
  final related = chat.related;
  final worktree = read != null && read == related.shown ? read : null;
  final place = ChangesPlace(
    file: _short(file),
    first: _short(first),
    last: _short(last),
    worktree: _short(worktree),
    worktreeScope: worktree == null ? null : _short(related.scope),
    diff: at != null && at.path == file ? at.place : null,
  );
  return place.isEmpty ? null : place;
}

String? _short(String? s) =>
    s != null && s.length <= ChangesPlace.longest ? s : null;

/// Puts back [kept], [chat]'s Changes view from the last launch, as the
/// daemon first lists the chat: the file and commits for its view to open
/// on, the diff's place, and the related worktree shown once the chat's
/// worktrees are listed, if it's still there and nothing was picked
/// meanwhile. Its diff is read again, as the click that first read it
/// still stands (ADR 0081's amendment of 2026-12-02): asked for as a click
/// asks, it's read once, by the chat's Changes view when it shows.
void putBackChanges(ChatState chat, ChangesPlace kept) {
  _shown[chat] ??= (kept.file, kept.first, kept.last, kept.worktree);
  if ((kept.file, kept.diff) case (final path?, final place?)) {
    putBackDiff(chat, (path: path, place: place));
  }
  final key = kept.worktree;
  if (key == null) return;
  final related = chat.related;
  void listed() {
    if (related.list.isEmpty) return; // not listed yet
    related.removeListener(listed);
    // One gone or removed since isn't read: the chat's folder shows.
    if (related.shown != null || related.recordOf(key)?.state != 'present') {
      return;
    }
    related.scope ??= kept.worktreeScope;
    related.pick(key);
  }

  related.addListener(listed);
  listed();
}
