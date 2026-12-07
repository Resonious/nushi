import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:nushi/browser/browser_pane.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/chat_view.dart';
import 'package:nushi/chats/details_panel.dart';
import 'package:nushi/chats/fork_chat.dart';
import 'package:nushi/chats/pane_order.dart';
import 'package:nushi/chats/side_chat.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/files/edit_bars.dart';
import 'package:nushi/files/files_pane.dart';
import 'package:nushi/settings/settings.dart' show filesTree;
import 'package:nushi/tasks/task_pane.dart';
import 'package:nushi/window/beside.dart';
import 'package:nushi/window/beside_fit.dart';

/// The panes that open beside a chat's transcript, left to right, each at
/// the width it opens at until dragged and its least and most: the side
/// chat and its own task's pane, the Files pane (its viewer and tree, ADR
/// 0123), a subagent's or a background command's pane (named as the old
/// Wider one was, so a width dragged then stays) or a workflow's, and the
/// browser, in that one's place.
abstract final class ChatPanes {
  /// The side chat has no most (it stopped at 640 until 2026-12-02): its
  /// edge is dragged as far as the transcript's least beside it leaves.
  static const side = PaneSpec(
    'side',
    initial: 380,
    min: 300,
    cap: double.infinity,
    squeezed: 240,
  );

  /// The viewer at 560 and the tree at 260 (`files_split.dart`); at its
  /// least, the viewer's 300 and the tree's 200. Its rows fold, so lying
  /// over the view it gives first, down to 200, before the rest narrow.
  static const files = PaneSpec(
    'filesPane',
    initial: 820,
    min: 500,
    cap: double.infinity,
    wide: true,
    squeezed: 200,
  );

  /// The Files pane with its viewer alone (its tree hidden, ⇧⌘Y, or a
  /// daemon older than the tree): the same width, so hiding the tree moves
  /// no edge, and the viewer's least.
  static const filesNoTree = PaneSpec(
    'filesPane',
    initial: 820,
    min: 300,
    cap: double.infinity,
    wide: true,
    squeezed: 200,
  );

  /// It opens at the details panel's width before that took its own (ADR
  /// 0092).
  static const subagent = PaneSpec(
    'subagent',
    initial: 264,
    min: 220,
    cap: double.infinity,
    wide: true,
  );

  /// A workflow's tree wants more room than a subagent's steps, and keeps
  /// its own width (ADR 0127).
  static const workflow = PaneSpec(
    'workflow',
    initial: 420,
    min: 280,
    cap: double.infinity,
    wide: true,
  );

  /// The side chat's own subagent's or command's pane, right of it: as
  /// [subagent], under a name of its own, since both can be open at once
  /// and the layout knows each pane by its name.
  static const sideSubagent = PaneSpec(
    'sideSubagent',
    initial: 264,
    min: 220,
    cap: double.infinity,
    wide: true,
  );

  /// The side chat's own workflow's pane, as [workflow], by its own name.
  static const sideWorkflow = PaneSpec(
    'sideWorkflow',
    initial: 420,
    min: 280,
    cap: double.infinity,
    wide: true,
  );

  static const browser = PaneSpec(
    'browser',
    initial: 560,
    min: 300,
    cap: double.infinity,
    wide: true,
  );
}

/// The panes open beside [chat]'s transcript, left to right, as the chat
/// view lays them out: a hidden side chat, or an archived chat's, isn't
/// placed, nor is the pane of a task opened in it (its own `pane`), which
/// lies right of it; a subagent's or a command's pane of the chat's own
/// takes the browser's place. [files] and [browser] count that pane as
/// open (the room it would take, when the agent asks for one).
List<PaneSpec> openPanes(
  ChatState chat,
  Daemon daemon, {
  bool files = false,
  bool browser = false,
  double room = double.infinity,
}) =>
    placedPanes(chat, daemon, files: files, browser: browser, room: room).shown;

/// [openPanes], and the [PaneSlot]s of those that gave way: in a [room]
/// where the open panes, each at its least, would lie over the transcript,
/// the ones opened earliest ([ChatState.paneOrder]) give way, one by one,
/// until the rest each keep their least beside it or one is left (the side
/// chat takes its task's pane with it, unless that one would be left).
/// They stay open, and are back once there's room or as they're opened
/// again. Two or more over the transcript would cover all of it and narrow
/// below the least their rows hold (`squeeze`); the user is in the pane
/// opened last.
({List<PaneSpec> shown, Set<String> away}) placedPanes(
  ChatState chat,
  Daemon daemon, {
  bool files = false,
  bool browser = false,
  double room = double.infinity,
}) {
  final id = chat.pane.value;
  final pane = id != null;
  final side = shownSide(chat);
  final sideId = side?.pane.value;
  final sideTask = sideId == null
      ? null
      : workflowPaneOpen(side!, sideId)
      ? ChatPanes.sideWorkflow
      : ChatPanes.sideSubagent;
  final own = pane && !browser
      ? workflowPaneOpen(chat, id)
            ? ChatPanes.workflow
            : ChatPanes.subagent
      : browser || chat.browser.shown.value != null
      ? ChatPanes.browser
      : null;
  final all = <(String, PaneSpec)>[
    if (side != null) (PaneSlot.side, ChatPanes.side),
    if (sideTask != null) (PaneSlot.sideTask, sideTask),
    if (files || filesOpen(chat))
      (
        PaneSlot.files,
        filesTree.value ? ChatPanes.files : ChatPanes.filesNoTree,
      ),
    if (own != null) (PaneSlot.own, own),
  ];
  final shown = [...all];
  bool over() => chatFit(
    room: room,
    panes: [for (final (_, p) in shown) p],
    saved: const {},
    wantRail: false,
  ).over;
  // Never opened first (left to right), then by when each was opened.
  final order = chat.paneOrder;
  final byAge = [...all]
    ..sort((a, b) {
      final byOrder = order.age(a.$1).compareTo(order.age(b.$1));
      return byOrder != 0 ? byOrder : all.indexOf(a).compareTo(all.indexOf(b));
    });
  for (final p in byAge) {
    if (shown.length < 2 || !over()) break;
    shown.remove(p);
    // The side chat's task pane lives with it, unless it's all that's left.
    if (p.$1 == PaneSlot.side && shown.length > 1) {
      shown.removeWhere((s) => s.$1 == PaneSlot.sideTask);
    }
  }
  return (
    shown: [for (final (_, p) in shown) p],
    away: {
      for (final (slot, _) in all)
        if (!shown.any((s) => s.$1 == slot)) slot,
    },
  );
}

/// Sets [chat]'s [ChatState.givenWay] to [away] after this frame, if it
/// changed: the header and the buttons that show it are built in this one.
/// The chat area says none off the Chat tab, where no pane shows.
void sayGivenWay(ChatState chat, Set<String> away) {
  if (setEquals(chat.givenWay.value, away)) return;
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => chat.givenWay.value = away,
  );
}

/// [chat]'s side chat while it's placed beside the transcript: open, not
/// hidden, and the chat not archived.
ChatState? shownSide(ChatState chat) =>
    chat.archived || chat.sideHidden.value ? null : chat.side.value;

/// [besideFit] for a chat's room with [panes] open: beside a pane dragged
/// as wide as it's wanted (a subagent's, the preview) the transcript keeps
/// [ChatView.leastBesideWide]; beside the rest, [ChatView.minWidth], and
/// beside the details rail [ChatView.leastBesideDetails] (ADR 0092).
BesideFit chatFit({
  required double room,
  required List<PaneSpec> panes,
  required Map<String, double> saved,
  required bool wantRail,
  Map<String, double> live = const {},
}) {
  final wide = panes.any((p) => p.wide);
  return besideFit(
    room: room,
    panes: panes,
    saved: saved,
    live: live,
    wantRail: wantRail,
    least: wide ? ChatView.leastBesideWide : ChatView.minWidth,
    railLeast: wide ? ChatView.leastBesideWide : ChatView.leastBesideDetails,
    rail: DetailsPanel.width,
  );
}

/// The panes open beside [chat]'s transcript, left to right ([openPanes]),
/// each at its own remembered width and closed on its own: the side chat
/// and the pane of a task opened in it (its own task, its Stop and reply
/// the side chat's), the Files pane, a subagent's or background command's
/// pane (or the browser in its place). The Files pane's tab row is
/// [fileTabsKey]'s and the browser's [browserTabsKey]'s, so each keeps its
/// scroll as its tabs change. The Files pane or the browser named [cover]
/// is expanded over all of it (ADR 0094), and [onExpand] toggles a pane's,
/// by its name. [room] is the chat area's width, for which give way when
/// they'd lie over the transcript ([placedPanes]).
List<SidePane> chatPanes(
  BuildContext context,
  ChatState chat,
  Daemon daemon, {
  required double room,
  required GlobalKey fileTabsKey,
  required GlobalKey browserTabsKey,
  required String? cover,
  required ValueChanged<String> onExpand,
}) {
  final side = chat.side.value;
  final id = chat.pane.value;
  final sideId = side?.pane.value;
  final (:shown, :away) = placedPanes(chat, daemon, room: room);
  sayGivenWay(chat, away);
  return [
    for (final spec in shown)
      SidePane.of(
        spec,
        child: switch (spec.name) {
          'side' => SideChat(
            key: ValueKey(side!.id),
            side: side,
            daemon: daemon,
            onHide: () => chat.sideHidden.value = true,
            onClose: () => endSide(context, daemon, chat),
            onKeep: () => keepSide(context, daemon, chat),
          ),
          'filesPane' => FilesPane(
            chat: chat,
            daemon: daemon,
            tabsKey: fileTabsKey,
            onClose: () => toggleFiles(chat),
            expanded: cover == spec.name,
            onExpand: () => onExpand(spec.name),
          ),
          // Keyed by its id: another subagent's pane is its own, its unsent
          // text too.
          'subagent' || 'workflow' => taskPane(
            chat: chat,
            daemon: daemon,
            id: id!,
            onClose: () => chat.pane.value = null,
          ),
          'sideSubagent' || 'sideWorkflow' => taskPane(
            chat: side!,
            daemon: daemon,
            id: sideId!,
            onClose: () => side.pane.value = null,
          ),
          _ => BrowserPane(
            key: ObjectKey(chat.browser.shown.value),
            chat: chat,
            tab: chat.browser.shown.value!,
            daemon: daemon,
            tabsKey: browserTabsKey,
            onClose: () => closeBrowser(chat),
            expanded: cover == spec.name,
            onExpand: () => onExpand(spec.name),
          ),
        },
      ),
  ];
}
