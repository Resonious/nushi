import 'dart:async' show FutureOr;
import 'dart:math';

import 'package:nushi/actions/app_actions.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/fork_chat.dart';
import 'package:nushi/chats/pane_order.dart';
import 'package:nushi/chats/side_toast.dart';
import 'package:nushi/chats/status.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/composing.dart';
import 'package:nushi/keys/keys.dart';
import 'package:nushi/keys/vim_chat_keys.dart';
import 'package:nushi/spelling/spell_field.dart';
import 'package:nushi/text/text_width.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/transcript.dart';
import 'package:nushi/transcript/transcript_loading.dart';
import 'package:nushi/transcript/turn_status.dart';
import 'package:nushi/window/pane_title.dart';
import 'package:nushi/window/panes.dart';
import 'package:nushi/window/top_notices.dart';

/// A side chat: a forked session beside the chat, which knows the
/// conversation so far but doesn't add to it; you can go back and forth in
/// it. ⇧⌘B or its − hides it ([toggleSide]), alive all the same; its ×
/// ends it ([endSide]: archived, with Undo), the only way to, unless Keep
/// as chat makes it a chat of its own ([keepSide]).
class SideChat extends StatelessWidget {
  const new({
    required this.side,
    required this.daemon,
    required this.onHide,
    required this.onClose,
    required this.onKeep,
    super.key,
  });

  final ChatState side;
  final Daemon daemon;
  final VoidCallback onHide;
  final FutureOr<void> Function() onClose;
  final FutureOr<void> Function() onKeep;

  @override
  Widget build(BuildContext context) {
    return StopKeys(
      chat: side,
      daemon: daemon,
      child: ComposingKeys(
        child: ListenableBuilder(
          listenable: side,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PaneHeader(
                end: PaneHeader.buttonsEnd,
                child: _Row(
                  side: side,
                  daemon: daemon,
                  onHide: onHide,
                  onClose: onClose,
                  onKeep: onKeep,
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      // A reply's spell check knows this agent's words.
                      child: SpellChat(
                        side,
                        child: Transcript(
                          chat: side,
                          daemon: daemon,
                          onReply: side.draft.addReply,
                        ),
                      ),
                    ),
                    // Not while the transcript waits for what it holds, or
                    // says why it couldn't load.
                    if (side.items.isEmpty &&
                        !awaitsTranscript(side) &&
                        side.loadError.isEmpty)
                      const _Empty(),
                  ],
                ),
              ),
              // The update card stands above them where it's over this pane
              // ([CardFloor], ADR 0128).
              UnderCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TurnStatus(side),
                    Composer(
                      chat: side,
                      daemon: daemon,
                      hint: 'Ask in the side chat',
                      commands: false,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens [chat]'s side chat ([DaemonSides.openSide]), with [selection] quoted
/// in its box when given: from a selection's "Side chat", the palette or
/// ⇧⌘B (Claude Code's /btw).
Future<void> askAside(
  BuildContext context,
  Daemon daemon,
  ChatState chat, [
  String selection = '',
]) async {
  try {
    await daemon.openSide(chat);
  } on Object catch (e) {
    if (context.mounted) showError(context, e);
  }
  showSide(chat);
  if (selection.isNotEmpty) chat.side.value?.draft.quote.value = selection;
}

/// ⇧⌘B: opens [chat]'s side chat when it has none, else hides it or shows
/// it again; given way to panes opened later (`openPanes`), it takes its
/// place back.
Future<void> toggleSide(
  BuildContext context,
  Daemon daemon,
  ChatState chat,
) async {
  if (chat.side.value == null) {
    await askAside(context, daemon, chat);
  } else if (sideChipShows(chat)) {
    showSide(chat);
  } else {
    chat.sideHidden.value = true;
  }
}

/// Shows [chat]'s side chat if hidden, or given way to panes opened later
/// (`openPanes`); what ended while it was is seen.
void showSide(ChatState chat) {
  chat.sideHidden.value = false;
  chat.paneOrder.raise(PaneSlot.side);
  chat.side.value?.done = false;
}

/// Whether [chat]'s header shows its side chat's chip: open, and hidden or
/// given way to panes opened later (`placedPanes`), so it's never out of
/// sight with nothing saying so.
bool sideChipShows(ChatState chat) =>
    chat.side.value != null &&
    (chat.sideHidden.value || chat.givenWay.value.contains(PaneSlot.side));

/// Ends [chat]'s side chat: its ×, the one way the user ends one. It goes
/// at once; the daemon archives one with messages ([DaemonSides.archiveSide])
/// and a toast says so, with Undo ([showArchivedSide]). One the daemon
/// can't archive (its agent can't reopen sessions) is deleted instead
/// ([DaemonSides.closeSide]), asking first.
Future<void> endSide(
  BuildContext context,
  Daemon daemon,
  ChatState chat,
) async {
  final side = chat.side.value;
  if (side == null) return;
  final String why; // why it couldn't be archived
  final toast = Toasts.maybeOf(context);
  try {
    final archived = await daemon.archiveSide(chat);
    if (archived.isNotEmpty && toast != null) {
      showArchivedSide(toast, daemon, chat, archived, was: side);
    }
    return;
  } on Object catch (e) {
    why = errorText(e);
  }
  if (!context.mounted || chat.side.value != side) return;
  if (!await confirm(
    context,
    'End the side chat?',
    "It can't be archived: $why. Its conversation is deleted; nothing "
        'from it is added to the chat.',
    'End',
    destructive: true,
  )) {
    return;
  }
  // It may have ended meanwhile (the daemon's doing) or been replaced.
  if (chat.side.value == side) daemon.closeSide(chat);
}

/// The header's chip while [chat]'s side chat is hidden: it shows it
/// again; its dot says when the side chat works, waits on the user, or
/// ended a turn not seen yet. In a header short of room it's its icon
/// alone ([words] false), its tooltip still saying what it does.
class SideChip extends StatelessWidget {
  const new(this.chat, {super.key, this.words = true});

  final ChatState chat;

  /// Whether it says Side chat beside its icon.
  final bool words;

  /// About how wide it is with its gap, for the header's room.
  static const width = 100.0;

  /// About how wide its icon alone is, its dot and gap with it.
  static const iconWidth = 40.0;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final side = chat.side.value;
    if (side == null || !sideChipShows(chat)) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: side,
      builder: (context, _) {
        final phase = side.phase;
        final marked = const [
          ChatPhase.waiting,
          ChatPhase.working,
          ChatPhase.background,
          ChatPhase.done,
        ].contains(phase);
        return Tap(
          tooltip: withKey(
            '${marked ? '${phaseWord(phase, t).$1}. ' : ''}Show the side chat',
            keyLabel(sideChatKey),
          ),
          onTap: () => showSide(chat),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.forum_outlined, size: 13, color: t.textSecondary),
              if (words) ...[
                const SizedBox(width: 5),
                Text('Side chat', style: theme.ui(t.textSecondary, size: 12)),
              ],
              if (marked) ...[const SizedBox(width: 4), ChatDot(chat: side)],
            ],
          ),
        );
      },
    );
  }
}

/// The side chat's top row: its name, what it is, Keep as chat, hide and
/// end. Narrowed for a narrow window (ADR 0123) it shortens its words, then
/// Keep as chat is its icon alone, never its buttons cut.
class _Row extends StatelessWidget {
  const new({
    required this.side,
    required this.daemon,
    required this.onHide,
    required this.onClose,
    required this.onKeep,
  });

  final ChatState side;
  final Daemon daemon;
  final VoidCallback onHide;
  final FutureOr<void> Function() onClose;
  final FutureOr<void> Function() onKeep;

  /// Under this, Keep as chat's words leave the name no room: its icon.
  static const wordsFrom = 240.0;

  /// Under this, the row's own icon leaves its three buttons no room.
  static const iconFrom = 140.0;

  /// An icon button's box here: its 15 and [IconTap.header] each side.
  static const double _button = 15 + 2 * IconTap.header;

  /// Keep as chat's words' width, as its [Tap] draws them.
  static double _keepWidth(BuildContext context, TextStyle style) =>
      textWidth(context, 'Keep as chat', style).ceilToDouble() + 12;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final can = canKeepSide(daemon, side);
    const keep = 'Keep as chat: a chat of its own in the sidebar';
    final keepStyle = theme.ui(can ? t.textSecondary : t.textMuted, size: 12);
    return LayoutBuilder(
      builder: (context, box) {
        final room = box.maxWidth;
        final icon = room >= iconFrom;
        // Its words while they leave the name its least, as measured.
        final words =
            room >=
            max(
              wordsFrom,
              (icon ? 22 : 0) +
                  PaneTitle.titleLeast +
                  _keepWidth(context, keepStyle) +
                  2 * _button,
            );
        return Row(
          children: [
            // Squeezed in a narrow window (ADR 0123), its buttons keep their
            // room and its icon goes; narrower than its three buttons, hide
            // goes (its key stays), then Keep as chat.
            if (icon) ...[
              Icon(Icons.forum_outlined, size: 14, color: t.textSecondary),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: PaneTitle(
                title: Text(
                  'Side chat',
                  style: theme.ui(t.text, size: 12, weight: FontWeight.w600),
                ),
                caption: Text(
                  'not added to the chat',
                  style: theme.ui(t.textMuted, size: 12),
                ),
              ),
            ),
            if (words)
              Tap(
                tooltip: keep,
                onTap: can ? onKeep : null,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Text('Keep as chat', style: keepStyle),
              )
            else if (room >= 2 * _button)
              IconTap(
                Icons.open_in_new,
                tooltip: keep,
                size: 15,
                padding: IconTap.header,
                onTap: can ? onKeep : null,
              ),
            if (room >= 3 * _button)
              IconTap(
                Icons.remove,
                tooltip: withKey('Hide the side chat', keyLabel(sideChatKey)),
                size: 15,
                padding: IconTap.header,
                onTap: onHide,
              ),
            IconTap(
              Icons.close,
              tooltip: 'End the side chat',
              size: 15,
              padding: IconTap.header,
              onTap: onClose,
            ),
          ],
        );
      },
    );
  }
}

/// What an empty side chat says it's for (issue 61).
const sideChatEmpty =
    'Ask about this chat here: the side chat knows the conversation so far, '
    'and nothing you say here is added to it.';

/// [sideChatEmpty] where the side chat's messages will be, until the first
/// is in.
class _Empty extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    return Positioned.fill(
      child: IgnorePointer(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                sideChatEmpty,
                textAlign: TextAlign.center,
                style: theme.ui(theme.t.textMuted),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
