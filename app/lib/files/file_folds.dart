import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:nushi/chats/chat.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/files/kept_by_file.dart';
import 'package:nushi/settings/settings.dart';
import 'package:sumi/sumi.dart' show CodeTextController, FoldState, KeptFold;

// The folds of each file in the Files pane, kept with its tab across
// launches (spec C.1.4; `folds.dart` is the transcript's): per chat, per
// file name in the chat's folder, `[[header, lastHidden, headHash,
// bodyHash], ...]` (`KeptFold.toJson`). The code view hands them to its
// controller as it opens ([foldsOpening]), which holds them until its
// first fold scan and finds each by its hashes within 200 lines, and
// tells this file of each fold change ([followFolds]); [keepFileFolds]
// saves them beside the places as the app goes to the back or quits.
// Bounds, stated once (spec C.1.4): [mostFolds] a file, the files of open
// or kept tabs, the last [mostFoldChats] chats changed, [mostFoldBytes]
// in all and [mostChatFoldBytes] a chat; a tab closing drops its folds;
// pretty-printed JSON and the phone keep none.
// A view's folds are taken as its controller's `FoldState` on each fold
// change (no work that grows with the folds on a toggle); they're turned
// into kept folds only when read or saved.

/// The most folds kept for a file, outermost first (`KeptFold`'s order).
const int mostFolds = 300;

/// The most chats whose folds are kept, the last changed.
const int mostFoldChats = 50;

/// The most bytes of JSON the folds take.
const int mostFoldBytes = 64 << 10;

/// The most bytes of JSON one chat's folds take: half of [mostFoldBytes],
/// so a chat with many files folded whole never pushes every other
/// chat's folds out (its files past it are left out, the open tabs'
/// first).
const int mostChatFoldBytes = mostFoldBytes ~/ 2;

/// `fileFoldsKept` (settings.dart) read from what's saved: by chat id,
/// then by the file's name in the chat's folder, its folds; a part of the
/// wrong type, or a fold `KeptFold.fromJson` refuses, is left out, and a
/// file keeps its first [mostFolds].
Map<String, Map<String, List<KeptFold>>> readFileFolds(Object? saved) => {
  if (saved is Map)
    for (final MapEntry(:key, :value) in saved.entries)
      if (key is String && value is Map)
        if (_files(value) case final f when f.isNotEmpty) key: f,
};

/// What's saved of `fileFoldsKept`.
Object? writeFileFolds(Map<String, Map<String, List<KeptFold>>> m) => {
  for (final MapEntry(key: id, value: files) in m.entries) id: _json(files),
};

Map<String, List<List<int>>> _json(Map<String, List<KeptFold>> files) => {
  for (final MapEntry(:key, :value) in files.entries)
    key: [for (final f in value) f.toJson()],
};

Map<String, List<KeptFold>> _files(Map<Object?, Object?> saved) => {
  for (final MapEntry(:key, :value) in saved.entries)
    if (key is String && key.isNotEmpty && value is List)
      if (_folds(value) case final f when f.isNotEmpty) key: f,
};

List<KeptFold> _folds(List<Object?> saved) =>
    [for (final v in saved) ?_fold(v)].take(mostFolds).toList();

KeptFold? _fold(Object? saved) {
  try {
    return KeptFold.fromJson(saved);
  } on FormatException {
    return null;
  }
}

/// One chat's folds as its views tell them: each file's view's folds as
/// they last changed, kept after it goes, dropped as its tab closes.
final class _Folds extends ChatKept<List<KeptFold>> {
  new(super.chat);

  /// By the file's name, its last view's folds as they last changed.
  final told = <String, FoldState>{};

  /// The file named [n]'s folds now: its last view's, else the last
  /// launch's; the first [mostFolds], outermost first.
  List<KeptFold> operator [](String n) {
    final folds = told[n]?.kept ?? fileFoldsKept.value[chat.id]?[n];
    return folds == null ? const [] : folds.take(mostFolds).toList();
  }

  @override
  List<KeptFold>? saving(String n) {
    final folds = this[n];
    return folds.isEmpty ? null : folds;
  }

  @override
  void closed(Set<String> open) =>
      told.removeWhere((n, _) => !open.contains(n));
}

final _kept = KeptByFile<List<KeptFold>, _Folds>(
  fileFoldsKept,
  _Folds.new,
  name: 'file folds',
  mostChats: mostFoldChats,
  bytes: mostFoldBytes,
  json: _json,
  fit: _fit,
  same: listEquals,
);

_Folds _foldsOf(ChatState chat) => _kept.of(chat);

/// The folds [chat]'s file [path] opens with in a code view: kept since
/// its view went, else the last launch's; none outside the Files pane
/// (no [chat]). The controller holds them until its first scan.
List<KeptFold> foldsOpening(ChatState? chat, String path) {
  if (chat == null) return const [];
  final folds = _foldsOf(chat);
  return folds[folds.name(path)];
}

/// [chat]'s file [path] shows in a code view of [controller]: its folds
/// are the controller's `keptFolds`, read on each update with
/// `foldsChanged`, kept for the file's next view until its tab closes.
/// One line in the view's `initState` (and where it opens another file);
/// a controller already followed (an edit's, which outlives its views) is
/// followed once.
void followFolds(ChatState? chat, String path, CodeTextController controller) {
  if (chat == null || _followed[controller] != null) return;
  _followed[controller] = true;
  final folds = _foldsOf(chat);
  final n = folds.name(path);
  controller.updates.addListener(() {
    if (controller.updates.value?.foldsChanged ?? false) {
      folds.told[n] = controller.folds;
    }
  });
}

/// The controllers whose folds are followed already.
final Expando<bool> _followed = Expando('folds followed');

/// [chat]'s file [path]'s folds now, as [keepFileFolds] would save them;
/// null when none.
List<KeptFold>? foldsOf(ChatState chat, String path) {
  final folds = _foldsOf(chat);
  final now = folds[folds.name(path)];
  return now.isEmpty ? null : now;
}

/// Saves the folds of every chat's open and kept tabs (the app going to
/// the back or quitting), within the bounds above; one save, and none
/// when nothing changed. `main.dart` calls it beside `keepFilePlaces`.
void keepFileFolds(Daemon d) => _kept.keep(d);

/// [files] in their order, less each that would take the chat past
/// [mostChatFoldBytes].
Map<String, List<KeptFold>> _fit(Map<String, List<KeptFold>> files) {
  final out = <String, List<KeptFold>>{};
  var size = 0;
  for (final MapEntry(:key, :value) in files.entries) {
    final bytes = utf8.encode(jsonEncode(_json({key: value}))).length;
    if (size + bytes > mostChatFoldBytes) continue;
    size += bytes;
    out[key] = value;
  }
  return out;
}
