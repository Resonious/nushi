import 'package:nushi/chat.dart';
import 'package:nushi/daemon.dart';
import 'package:sumi/sumi.dart' show CodeTextController, KeptFold;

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
// in all; a tab closing drops its folds; pretty-printed JSON and the
// phone keep none.
// The signatures are S3's freeze; the kept-folds lane fills the bodies.

/// The most folds kept for a file, outermost first (`KeptFold`'s order).
const int mostFolds = 300;

/// The most chats whose folds are kept, the last changed.
const int mostFoldChats = 50;

/// The most bytes of JSON the folds take.
const int mostFoldBytes = 64 << 10;

/// `fileFoldsKept` (settings.dart) read from what's saved: by chat id,
/// then by the file's name in the chat's folder, its folds; a part of the
/// wrong type, or a fold `KeptFold.fromJson` refuses, is left out, and a
/// file keeps its first [mostFolds].
Map<String, Map<String, List<KeptFold>>> readFileFolds(Object? saved) =>
    const {};

/// What's saved of `fileFoldsKept`.
Object? writeFileFolds(Map<String, Map<String, List<KeptFold>>> m) => {
  for (final MapEntry(key: id, value: files) in m.entries)
    id: {
      for (final MapEntry(:key, :value) in files.entries)
        key: [for (final f in value) f.toJson()],
    },
};

/// The folds [chat]'s file [path] opens with in a code view: kept since
/// its view went, else the last launch's; none outside the Files pane
/// (no [chat]). The controller holds them until its first scan.
List<KeptFold> foldsOpening(ChatState? chat, String path) => const [];

/// [chat]'s file [path] shows in a code view of [controller]: its folds
/// are the controller's `keptFolds`, read on each update with
/// `foldsChanged`, kept for the file's next view until its tab closes.
/// One line in the view's `initState` (and where it opens another file).
void followFolds(ChatState? chat, String path, CodeTextController controller) {}

/// [chat]'s file [path]'s folds now, as [keepFileFolds] would save them;
/// null when none.
List<KeptFold>? foldsOf(ChatState chat, String path) => null;

/// Saves the folds of every chat's open and kept tabs (the app going to
/// the back or quitting), within the bounds above; one save, and none
/// when nothing changed. `main.dart` calls it beside `keepFilePlaces`.
void keepFileFolds(Daemon d) {}
