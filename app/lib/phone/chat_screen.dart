import 'dart:async';

import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/chat_files.dart';
import 'package:nushi/chats/fork_chat.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/github_link_chip.dart';
import 'package:nushi/phone/artifacts_screen.dart';
import 'package:nushi/phone/chat_sheet.dart';
import 'package:nushi/phone/chats_screen.dart';
import 'package:nushi/phone/connection_bar.dart';
import 'package:nushi/phone/new_chat_screen.dart';
import 'package:nushi/phone/phone.dart';
import 'package:nushi/phone/preview_screen.dart';
import 'package:nushi/phone/ui.dart';
import 'package:nushi/preview/preview.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/transcript.dart';
import 'package:nushi/transcript/turn_status.dart';

/// A chat on the phone: the Mac's transcript (messages, tool rows
/// collapsed, plans, subagents, answerable prompts and questions) and its
/// composer (send, queue, stop and send, stop); Artifacts in its bar lists
/// the files it wrote, to preview.
class ChatScreen extends StatelessWidget {
  const new(this.phone, this.chat, {super.key});

  final Phone phone;
  final ChatState chat;

  @override
  Widget build(BuildContext context) {
    final daemon = phone.daemon!;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return ListenableBuilder(
      listenable: Listenable.merge([chat, daemon]),
      builder: (context, _) => PhoneScreen(
        title: chat.shownTitle,
        actions: [
          if (chatFilesOf(chat).isNotEmpty)
            ListenableBuilder(
              listenable: chat.opened,
              builder: (context, _) => ArtifactsAction(
                chatArtifacts(chat, pins: false).recent.length,
                onTap: () => ArtifactsScreen.open(context, daemon, chat),
              ),
            ),
          PhoneIcon(
            Icons.more_horiz,
            label: 'Chat',
            // design: the sheet waits on the user; a fork says its own wait
            onTap: () => unawaited(
              showChatSheet(
                context,
                daemon,
                chat,
                onFork: () => unawaited(_fork(context, daemon)),
              ),
            ),
          ),
        ],
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConnectionBar(phone),
            // Not while typing: on its side, the keyboard leaves no room
            // for it beside the composer, and a call the daemon lacks
            // still says the same. Read here, above the screen's Scaffold,
            // whose body has the keyboard taken out.
            if (!typing) OldDaemonBar(phone),
            Expanded(
              child: _Body(
                chat,
                (afterSkeleton) => Previews(
                  open: (path) =>
                      PreviewScreen.open(context, daemon, chat, path),
                  // Link chips, a tap opens the address as any link
                  // does; no linking on the phone (ADR 0117).
                  child: GitHubLinks(
                    daemon: daemon,
                    child: Transcript(
                      chat: chat,
                      daemon: daemon,
                      header: chat.older > 0 ? Earlier(daemon, chat) : null,
                      onReply: chat.archived || chat.sessionGone
                          ? null
                          : chat.draft.addReply,
                      loading: (percent) =>
                          TranscriptSkeleton(chat, percent: percent),
                      loadingAtOnce: afterSkeleton,
                    ),
                  ),
                ),
              ),
            ),
            // The screen's room is the box's: the line folds between turns.
            TurnStatus(chat, keepsRoom: false),
          ],
        ),
        bottom: chat.archived
            ? null
            : chat.sessionGone
            ? ExpiredBar(phone, chat)
            : Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: Composer(chat: chat, daemon: daemon, folder: true),
              ),
      ),
    );
  }

  /// Forks the chat and shows the fork on a screen of its own, over this
  /// one; the toast's Undo comes back to this one, if it's still open.
  Future<void> _fork(BuildContext context, Daemon daemon) async {
    final here = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    final fork = await forkChat(
      context,
      daemon,
      chat,
      select: false,
      back: () {
        if (here != null && here.isActive) {
          navigator.popUntil((r) => r == here);
        }
      },
    );
    if (fork != null && context.mounted) {
      await openPhoneChat(context, phone, fork);
    }
  }
}

/// In place of the composer for a chat whose agent deleted its session, as
/// the Mac has it: read-only (a message would fail), with a new chat in
/// its folder.
class ExpiredBar extends StatelessWidget {
  const new(this.phone, this.chat, {super.key});

  final Phone phone;
  final ChatState chat;

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.line)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        spacing: 8,
        children: [
          Icon(Icons.history_toggle_off, size: 16, color: t.textMuted),
          Expanded(
            child: Text(
              chat.items.any((it) => it.kind != ItemKind.ITEM_KIND_NOTICE)
                  ? 'Read-only: Nushi’s copy of the transcript.'
                  : 'Read-only.',
              style: phoneText(context, color: t.textSecondary, size: 14),
            ),
          ),
          PhoneLink(
            'New chat here',
            onTap: () => newPhoneChat(
              context,
              phone,
              folder: chat.scratch ? '' : chat.folder,
            ),
          ),
        ],
      ),
    );
  }
}

/// Above a chat's recent part: how many items come before it, and a tap
/// (or scrolling up) takes the next page.
class Earlier extends StatelessWidget {
  const new(this.daemon, this.chat, {super.key});

  final Daemon daemon;
  final ChatState chat;

  @override
  Widget build(BuildContext context) {
    final n = chat.older;
    return SizedBox(
      height: touch,
      child: Center(
        child: chat.loadingOlder
            ? const PhoneSpinner()
            : PhoneLink(
                n == 1 ? '1 earlier item' : '$n earlier items',
                onTap: () => daemon.loadOlder(chat),
              ),
      ),
    );
  }
}

/// The chat's transcript ([transcript]), its skeleton until the snapshot
/// is in. The transcript's own look while it can't be seen is the same
/// skeleton: after this one it shows at once, so the two follow with no
/// blank or move between; a chat opened loaded waits as the Mac does, so
/// a short fill to where it was left never flashes it.
class _Body extends StatefulWidget {
  const new(this.chat, this.transcript);

  final ChatState chat;
  final Widget Function(bool afterSkeleton) transcript;

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  bool _skeleton = false; // the skeleton showed

  @override
  Widget build(BuildContext context) {
    final chat = widget.chat;
    if (!chat.loaded && chat.items.isEmpty) {
      _skeleton = true;
      return TranscriptSkeleton(chat);
    }
    return widget.transcript(_skeleton);
  }
}

/// What shows while a chat's transcript is on its way, or fills in unseen
/// to where it was left: the shape of a conversation, never a blank
/// screen, with how much is built once that is known ([percent]); after a
/// failed try, that it's trying again.
class TranscriptSkeleton extends StatelessWidget {
  const new(this.chat, {super.key, this.percent});

  final ChatState chat;
  final int? percent;

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    Widget bar(double width, {double height = 12}) => Container(
      width: width,
      height: height,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: t.raised,
        borderRadius: BorderRadius.circular(NushiTheme.tag),
      ),
    );
    return Semantics(
      label: percent == null
          ? 'Loading the chat'
          : 'Loading the chat, $percent%',
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth - 40;
          return ClipRect(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: bar(w * 0.6, height: 36),
                    ),
                    const SizedBox(height: 8),
                    bar(w * 0.95),
                    bar(w * 0.85),
                    bar(w * 0.5),
                    const SizedBox(height: 8),
                    bar(w * 0.7, height: 28),
                    const SizedBox(height: 16),
                  ],
                  Row(
                    children: [
                      const PhoneSpinner(),
                      const SizedBox(width: 10),
                      Text(
                        chat.loadError.isNotEmpty
                            ? "Couldn't load it yet: trying again"
                            : percent == null
                            ? 'Loading the chat…'
                            : 'Loading the chat… $percent%',
                        style: phoneText(
                          context,
                          size: 13,
                          color: t.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
