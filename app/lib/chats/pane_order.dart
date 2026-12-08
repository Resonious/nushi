import 'package:flutter/foundation.dart';

/// The places a chat's side panes take, for which was opened when
/// ([PaneOrder]): the side chat, its task's pane, Files, and the chat's own
/// task pane or the browser, which takes its place.
abstract final class PaneSlot {
  static const side = 'side';
  static const sideTask = 'sideTask';
  static const files = 'files';
  static const own = 'own';
}

/// A chat's [PaneSlot]s by when each was last opened, the last opened
/// last: in a room where the open panes can't each keep their least beside
/// the transcript, the ones opened earliest give way (`openPanes`), so each
/// press shows what it names. In the app's memory only.
class PaneOrder extends ValueNotifier<List<String>> {
  new() : super(const []);

  /// [slot] was opened, or pressed again: it's the last opened now.
  void raise(String slot) {
    if (value.isNotEmpty && value.last == slot) return;
    value = [...value.where((s) => s != slot), slot];
  }

  /// When [slot] was last opened, for sorting: -1 for never.
  int age(String slot) => value.indexOf(slot);
}
