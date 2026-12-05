import 'package:nushi/changes/review.dart' show reviewToBox;
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/side_chat.dart' show showSide;
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';

/// Where a Send to agent puts its reply cards: the chat's box, as it always
/// has, or its side chat's while it has one (asked 2026-12-02: review
/// comments sent to the side chat instead). The cards are the same either
/// way; only the box differs.
enum SendTo { chat, side }

/// The chat whose box takes what's sent [to]: [chat], or its side chat,
/// shown if it was hidden. Null when [to] is the side chat and [chat] has
/// none now (it ended while the menu was open): then nothing is sent, not
/// to the chat either, which the user didn't pick.
ChatState? sendTarget(ChatState chat, SendTo to) {
  if (to == SendTo.chat) return chat;
  final side = chat.side.value;
  if (side == null) return null;
  showSide(chat);
  return side;
}

/// The box [to] fills, as a toast names it.
String boxWords(SendTo to) =>
    to == SendTo.chat ? "the chat's box" : "the side chat's box";

/// What a toast says of [sent] cards put in the box [to] fills, [added] of
/// them new there: "Added to the chat's box: CI / ruff", "Added 6 to
/// the side chat's box", "Added 4 to the chat's box; 2 were there
/// already", "Already in the chat's box: CI / ruff".
String sentWords(int sent, int added, String what, {SendTo to = .chat}) {
  final box = boxWords(to);
  final there = sent - added;
  if (sent == 1 || (added == 0 && what.isNotEmpty)) {
    return added > 0 ? 'Added to $box: $what' : 'Already in $box: $what';
  }
  if (added == 0) return 'All $sent are in $box already';
  final also = there == 0
      ? ''
      : '; $there ${there == 1 ? 'was' : 'were'} there already';
  return 'Added $added to $box$also';
}

/// Send to agent in Changes, or over the box: [chat]'s review comments as
/// reply cards in the box [to] picks ([reviewToBox]); the chat's own shows
/// them as it always has, and a toast says so when they went to the side
/// chat's.
void sendReview(BuildContext context, ChatState chat, SendTo to) {
  final toast = Toasts.maybeOf(context);
  final box = sendTarget(chat, to);
  if (box == null) return showToast(toast, sideEnded);
  final n = reviewToBox(chat, into: box);
  if (to == .side && n > 0) {
    showToast(toast, sentWords(n, n, 'a review comment', to: to));
  }
}

/// What a toast says when the side chat ended before its choice was picked.
const sideEnded = 'The side chat has ended, so nothing was sent';

/// The choices beside a Send to agent while the chat has a side chat: Send
/// to chat, what the button itself does, and Send to side chat.
List<MenuEntry> sendToEntries(void Function(SendTo to) send) => [
  MenuEntry(
    'Send to chat',
    icon: Icons.subdirectory_arrow_right,
    onPick: () => send(SendTo.chat),
    running: 'Sending…',
  ),
  MenuEntry(
    'Send to side chat',
    icon: Icons.forum_outlined,
    onPick: () => send(SendTo.side),
    running: 'Sending…',
  ),
];

/// [button], a Send to agent, as it is; while [side] (the chat has a side
/// chat), a [SplitButton] of [label] and [kind] instead, its ▾ the
/// [sendToEntries]. Pressing its main part sends to the chat, as [button]
/// does, so nothing changes for someone who doesn't care.
Widget sendSplit({
  required bool side,
  required Widget button,
  required String label,
  required void Function(SendTo to)? onSend,
  ButtonKind kind = ButtonKind.primary,
  String tooltip = '',
}) {
  if (!side) return button;
  return SplitButton(
    label: label,
    kind: kind,
    tooltip: tooltip,
    menuTooltip: 'Send to the chat or its side chat',
    onPressed: onSend == null ? null : () => onSend(SendTo.chat),
    entries: onSend == null ? const [] : sendToEntries(onSend),
  );
}

/// [icon], a Send to agent with no room for a ▾ (an arrow alone), as it
/// is; while [side], a right-click on it offers the [sendToEntries].
Widget sendIconMenu({
  required bool side,
  required Widget icon,
  required void Function(SendTo to) onSend,
}) {
  if (!side) return icon;
  return Menu(
    entries: sendToEntries(onSend),
    builder: (context, open) => GestureDetector(
      onSecondaryTapUp: (d) => open(d.localPosition),
      child: icon,
    ),
  );
}
