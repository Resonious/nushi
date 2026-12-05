import 'package:flutter/widgets.dart';

import 'package:nushi/chats/chat_looks.dart' show lastOf;
import 'package:nushi/settings/settings.dart';

// Tool calls and thoughts opened by hand, kept by chat across launches
// (ADR 0027's amendment of 2026-12-02): an update quits the app, and a
// call left open opens again.

/// The chat whose transcript is below: what's opened in it is kept as
/// that chat's ([chatFolds]). None (a view of items with no chat) keeps
/// nothing across launches.
class FoldScope extends InheritedWidget {
  const new({required this.chatId, required super.child, super.key});

  final String chatId;

  /// The chat id of the transcript around [context], if any; no
  /// dependency: a fold reads it once.
  static String? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FoldScope>()?.chatId;

  @override
  bool updateShouldNotify(FoldScope old) => old.chatId != chatId;
}

/// How many folds a chat keeps open (the last opened), how many chats
/// keep theirs (the last changed), and at most how much of `app.json`
/// they take.
const foldsKept = 200;
const foldChats = 20;
const int foldBytes = 32 << 10;

/// Whether one of [ids] was opened in [chatId]'s transcript in the last
/// launch.
bool keptOpen(String? chatId, List<String> ids) {
  if (chatId == null || ids.isEmpty) return false;
  final open = chatFolds.value[chatId];
  return open != null && ids.any(open.contains);
}

/// Keeps [id] open in [chatId]'s transcript, or no longer ([open] false:
/// [ids], all its own, go); a chat's opened last go last, the first past
/// [foldsKept] dropped.
void keepFold(
  String? chatId,
  String id, {
  required bool open,
  List<String>? ids,
}) {
  if (chatId == null) return;
  final was = chatFolds.value[chatId] ?? const [];
  final gone = {id, ...?ids};
  final now = [...was.where((f) => !gone.contains(f)), if (open) id];
  final rest = {...chatFolds.value}..remove(chatId);
  chatFolds.value = lastOf(
    {
      ...rest,
      if (now.isNotEmpty)
        chatId: now.sublist(
          now.length > foldsKept ? now.length - foldsKept : 0,
        ),
    },
    most: foldChats,
    bytes: foldBytes,
  );
}
