import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/move_here.dart';
import 'package:nushi/chats/rewind.dart';
import 'package:nushi/chats/sign_in.dart';
import 'package:nushi/composer/draft.dart';
import 'package:nushi/composer/file_cards.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/controls/folder_button.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/images/chat_images.dart';
import 'package:nushi/images/images.dart';
import 'package:nushi/keys/vim_chat_keys.dart';
import 'package:nushi/tasks/workflow_card.dart';
import 'package:nushi/tasks/workflows.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/cards.dart';
import 'package:nushi/transcript/chat_column.dart';
import 'package:nushi/transcript/file_links.dart';
import 'package:nushi/transcript/findings.dart';
import 'package:nushi/transcript/findings_card.dart';
import 'package:nushi/transcript/history_mark.dart';
import 'package:nushi/transcript/message_actions.dart';
import 'package:nushi/transcript/message_pins.dart';
import 'package:nushi/transcript/plan_view.dart';
import 'package:nushi/transcript/questions/question_card.dart';
import 'package:nushi/transcript/stop_label.dart';
import 'package:nushi/transcript/thinking.dart';
import 'package:nushi/transcript/tool_calls.dart';
import 'package:nushi/transcript/turn_retry.dart';

/// The widest a user message's bubble goes (ADR 0076).
const _bubbleWidth = 640.0;

/// One item of a transcript, by its kind.
class ItemView extends StatelessWidget {
  const new(
    this.item,
    this.chat,
    this.daemon, {
    required this.live,
    required this.still,
    super.key,
    this.onRewind,
    this.onFork,
    this.pinned = false,
    this.onPin,
    this.moveHere = false,
  });

  final Item item;
  final ChatState chat;
  final Daemon daemon;

  /// The newest item while the agent works.
  final bool live;

  /// The agent waits on the user (a tool call isn't running then).
  final bool still;

  /// Rewinds the chat to just before this user message, if it can be.
  final VoidCallback? onRewind;

  /// Forks a new chat up to this agent message, if it can be.
  final VoidCallback? onFork;

  /// The message is pinned (ADR 0085): its pin action shows held down.
  final bool pinned;

  /// Pins or unpins it, if it can be: one of the agent's messages.
  final VoidCallback? onPin;

  /// It's the chat's [moveOffer], on the Mac: its row offers Move chat
  /// here, and only then keeps the button's room (ADR 0150).
  final bool moveHere;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    switch (item.kind) {
      case ItemKind.ITEM_KIND_USER_MESSAGE:
        final phone = TouchTargets.of(context);
        if (!phone) return _bubble(context);
        // On the phone a band across the transcript, the heading of the
        // agent's work that follows it.
        return RewindTarget(
          onRewind: onRewind,
          child: LayoutBuilder(
            builder: (context, box) => Container(
              padding: EdgeInsets.fromLTRB(
                chatSides(context, box.maxWidth).left,
                12,
                36,
                12,
              ),
              alignment: Alignment.topLeft,
              color: t.userBand,
              child: _contents(context),
            ),
          ),
        );
      case ItemKind.ITEM_KIND_TOOL_CALL:
        if (item.hasFindings()) return FindingsCard(item.findings, chat);
        if (isWorkflow(item)) {
          return WorkflowCard(item, chat, daemon: daemon, still: still);
        }
        return ToolCallView(
          item,
          still: still,
          refs: _refs,
          offer: moveHere ? MoveHereButton(item, chat, daemon) : null,
        );
      case ItemKind.ITEM_KIND_QUESTION:
        return QuestionCard(
          item,
          agent: chat.agentName,
          // The chat keeps what's written in one that waits; a settled
          // one (answered, cancelled, ended with its turn) shows no draft,
          // and what was kept for it goes here, where it would be made.
          draft: item.status == 'pending'
              ? chat.answers.putIfAbsent(item.id, QuestionDraft.new)
              : chat.answers.remove(item.id) ?? QuestionDraft(),
          onAnswer: (answer) async {
            await daemon.client.answerQuestion(
              AnswerQuestionRequest(
                chatId: chat.id,
                itemId: item.id,
                decline: answer == null,
                answers: answer,
              ),
            );
            chat.answers.remove(item.id); // sent: nothing to keep
          },
        );
      case ItemKind.ITEM_KIND_THOUGHT:
        return ThoughtView(item, live: live);
      case ItemKind.ITEM_KIND_PLAN:
        return PlanView(item, chat, pinnable: true);
      case ItemKind.ITEM_KIND_NOTICE
          when item.status == 'compacted' || item.status == 'history_differs':
        return HistoryMark(item, agent: chat.agentName);
      // Its agent isn't signed in: the ways it signs itself in, a failed
      // reopen's options (ADR 0145). The phone keeps the plain notice, with
      // Try again: the login opens the Mac's browser.
      case ItemKind.ITEM_KIND_NOTICE
          when item.status == 'reopen_failed' &&
              item.options.isNotEmpty &&
              !daemon.remote:
        return SignInCard(item, chat, daemon);
      case ItemKind.ITEM_KIND_NOTICE:
        final (icon, color) = switch (item.status) {
          'cancelled' => (Icons.stop_circle_outlined, t.textMuted),
          'taken_back' => (Icons.undo, t.textMuted),
          // The agent working on its own: a chapter without a message.
          'own_turn' => (Icons.update, t.textMuted),
          // Nushi named the worktree's branch after the chat, or the
          // folder was switched to another branch.
          'branch_renamed' ||
          'branch_switched' => (Icons.account_tree_outlined, t.textMuted),
          'error' ||
          'turn_failed' ||
          'not_ready' ||
          'folder_gone' ||
          'reopen_failed' => (Icons.error_outline, t.crashed),
          // Its agent deleted the session: nothing broke.
          'session_gone' => (Icons.history_toggle_off, t.textMuted),
          // The agent's own notice, not its model's words (Claude Code's),
          // or what a command Nushi ran in its place did (Claude's /plan).
          'agent_notice' || 'command' => (Icons.info_outline, t.textMuted),
          'agent_warning' => (Icons.warning_amber_rounded, t.needs),
          _ => (Icons.info_outline, t.needs),
        };
        // A reopen or a turn that failed: what helps.
        final again = failedTurnRetry(chat, item);
        final fix = switch (item.status) {
          'not_ready' => (
            'Set up…',
            () => daemon.openSettings(
              section: SettingsSection.agents,
              agent: chat.agent,
            ),
          ),
          'folder_gone' => (
            'Move…',
            () => moveChat(context, daemon, chat, gone: true),
          ),
          'reopen_failed' => ('Try again', () => daemon.reopen(chat)),
          // Continue when the turn got somewhere, else Try again.
          'turn_failed' when again != null => (
            again.label,
            () => tryOrShow(context, () async {
              // Its images, if they came as references, go whole.
              final r = again.request;
              final images = await daemon.images.whole(chat.id, r.images);
              await daemon.sendPrompt(
                r.deepCopy()
                  ..images.clear()
                  ..images.addAll(images),
              );
            }),
          ),
          // A session gone: the bar in the composer's place has Delete….
          _ => null,
        };
        return Row(
          spacing: 6,
          children: [
            Icon(icon, size: 14, color: color),
            Expanded(child: Text(item.text, style: theme.ui(color, size: 12))),
            if (fix case (final label, final onPressed))
              Button(label: label, onPressed: chat.busy ? null : onPressed),
          ],
        );
      case ItemKind.ITEM_KIND_AGENT_MESSAGE
          when item.status == 'stopped_by_safeguards':
        return StoppedView(item);
      case ItemKind.ITEM_KIND_PERMISSION:
        return PermissionCard(
          item,
          onAnswer: (option) => daemon.client.answerPermission(
            AnswerPermissionRequest(
              chatId: chat.id,
              itemId: item.id,
              optionId: option,
            ),
          ),
        );
      // The agent's messages, and kinds a newer daemon sends: ItemKind is
      // a protobuf enum, so a switch on it can't be exhaustive.
      // ignore: no_default_cases
      default:
        // A review's findings written as JSON (Claude's /code-review run
        // in a terminal, without ReportFindings: ADR 0035) show as their
        // card.
        final found = findingsInText(item.text);
        final message = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            if (found == null)
              LinkedMarkdown(item.text, chat, daemon, live: live)
            else ...[
              if (found.before.isNotEmpty)
                LinkedMarkdown(found.before, chat, daemon, live: false),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: FindingsCard(
                  found.findings,
                  chat,
                  json: found.json,
                  key: const ValueKey('findings'),
                ),
              ),
              if (found.after.isNotEmpty)
                LinkedMarkdown(found.after, chat, daemon, live: live),
            ],
            if (item.images.isNotEmpty)
              Thumbnails(item.images, size: 240, refs: _refs),
          ],
        );
        if (TouchTargets.of(context)) return message;
        return MessageActions(
          actions: () => [
            // As Claude's: Copy, Fork, then the pin.
            CopyAction(item.text),
            if (onFork case final fork?)
              IconTap(
                Icons.call_split,
                size: 15,
                color: t.textMuted,
                tooltip: 'Fork from here: a new chat up to this message',
                onTap: fork,
              ),
            if (onPin case final pin?) PinAction(pinned: pinned, onTap: pin),
            if (item.sent != 0) MessageTime(item.sent.toInt()),
          ],
          child: message,
        );
    }
  }

  /// Where the item's images that came as references come from.
  ImageRefs get _refs => (images: daemon.images, chatId: chat.id);

  /// Whether something of the agent's follows this message: it read it.
  bool get _answered => chat.items
      .skip(chat.items.indexOf(item) + 1)
      .any(
        (i) => i.kind != ItemKind.ITEM_KIND_USER_MESSAGE && i.parent.isEmpty,
      );

  /// A user message on the Mac: a bubble at the column's right, its actions
  /// under it on hover.
  Widget _bubble(BuildContext context) {
    final t = NushiTheme.of(context).t;
    return MessageActions(
      end: true,
      actions: () => [
        ReadMark(read: _answered, agent: chat.agentName),
        if (item.sent != 0) MessageTime(item.sent.toInt()),
        CopyAction(item.text),
        if (onRewind case final rewind?)
          IconTap(
            Icons.history,
            size: 15,
            color: t.textMuted,
            tooltip: withKey('Rewind to here', rewindKeyText ?? ''),
            onTap: rewind,
          ),
      ],
      child: RewindTarget(
        onRewind: onRewind,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _bubbleWidth),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: t.userBand,
              borderRadius: BorderRadius.circular(NushiTheme.panel),
            ),
            child: _contents(context),
          ),
        ),
      ),
    );
  }

  /// A user message's contents, in its band or its bubble.
  Widget _contents(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 6,
    children: [
      if (item.toSubagentName.isNotEmpty) _ToSubagentMark(item, chat),
      if (item.images.isNotEmpty) Thumbnails(item.images, refs: _refs),
      ?messageFiles(context, item, chat),
      if (item.text.isNotEmpty) UserMessageText(item.text),
    ],
  );
}

/// Which subagent a message was for (the agent was asked to pass it on, or
/// to stop it or a background command), and how that went: the band's
/// marker, in the chat's transcript and in the subagent's pane, where it
/// shows among the subagent's steps. A click opens the subagent's pane.
class _ToSubagentMark extends StatelessWidget {
  const new(this.item, this.chat);

  final Item item;
  final ChatState chat;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final agent = chat.agentName;
    final stop = item.toSubagentStop;
    final (state, color) = switch (item.toSubagentState) {
      'sending' when stop => ('waiting for $agent to stop it', t.userBandMuted),
      'relayed' when stop => ('stopped', t.userBandMuted),
      'failed' when stop => ('$agent didn’t stop it', t.crashed),
      'sending' => ('waiting for $agent to pass it on', t.userBandMuted),
      'relayed' => ('passed on', t.userBandMuted),
      'failed' => ('$agent didn’t pass it on', t.crashed),
      _ => ('', t.userBandMuted),
    };
    // A stop is one line, as it was queued (stopLabel); the command it
    // stops can be many.
    final label = stop
        ? Text.rich(
            TextSpan(
              children: [
                stopLabel(
                  theme,
                  t.userBandMuted,
                  chat,
                  name: item.toSubagentName,
                  call: item.toSubagent,
                ),
                // A gap, not a comma: after a command's code ink a comma
                // reads as part of the command.
                if (state.isNotEmpty) ...[
                  const WidgetSpan(child: SizedBox(width: 8)),
                  TextSpan(text: state, style: theme.ui(color, size: 12)),
                ],
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          )
        : Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '→ ${item.toSubagentName}',
                  style: theme.ui(
                    t.userBandMuted,
                    size: 12,
                    weight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: ', through $agent${state.isEmpty ? '' : ', $state'}',
                  style: theme.ui(color, size: 12),
                ),
              ],
            ),
          );
    if (item.toSubagent.isEmpty) return label;
    return Align(
      alignment: Alignment.centerLeft,
      child: Tap(
        onTap: () => chat.pane.value = item.toSubagent,
        tooltip: 'Open ${stopCommand(item.toSubagentName)}’s steps',
        child: label,
      ),
    );
  }
}
