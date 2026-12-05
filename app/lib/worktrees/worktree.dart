import 'package:nushi/changes/chat_changes.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/folder_button.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/settings/settings_rows.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/worktrees/branch_dialogs.dart';
import 'package:nushi/worktrees/branch_menu.dart';
import 'package:nushi/worktrees/cleanup_parts.dart';

/// The icon that marks a worktree.
const IconData worktreeIcon = Icons.account_tree_outlined;

/// The Environment widget's worktree rows for a chat in a git repository:
/// its branch, a menu ([BranchMenu]: switch the folder's branch, or in a
/// worktree move to another), with the worktree icon and Rename branch…
/// (between turns) for a worktree chat, and its base; for a chat without
/// messages a "New worktree" switch, which moves it into a new worktree or
/// back (this chat only: the next new chat starts without one); outside a
/// worktree, the Worktree row ([WorktreeMenu]): New worktree… (but for a
/// chat without messages, which has the switch) and the repository's
/// other worktrees. [branch] is the branch checked out in
/// the chat's folder, [list] what ListBranches said of it, asked again
/// by [onOpen], [error] why its last ask failed; [onChanged] once Rename
/// branch… renamed it or a switch switched it, [onChanges] shows the
/// Changes view.
List<(String?, Widget)> worktreeRows(
  BuildContext context,
  ChatState chat,
  Daemon daemon,
  String branch, {
  ListBranchesResponse? list,
  String? error,
  VoidCallback? onOpen,
  VoidCallback? onChanged,
  VoidCallback? onChanges,
}) {
  final wt = chat.worktree;
  final offer = !chat.archived;
  final can = offer && !chat.busy && !chat.waiting;
  final menu = offer && wt == null
      ? WorktreeMenu(
          chat: chat,
          daemon: daemon,
          list: list,
          error: error,
          onOpen: onOpen,
          onNew: chat.fresh ? null : () => _confirmMove(context, chat, daemon),
        )
      : null;
  return [
    (
      'Branch',
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: BranchMenu(
              chat: chat,
              daemon: daemon,
              branch: branch,
              list: list,
              error: error,
              onOpen: onOpen,
              onSwitched: onChanged,
              onChanges: onChanges,
            ),
          ),
          if (wt != null) ...[
            const SizedBox(width: 2),
            // Within the row's height: the icon's tint overhangs it.
            SizedBox(
              width: 16,
              height: 16,
              child: OverflowBox(
                maxWidth: 24,
                maxHeight: 24,
                child: IconTap(
                  Icons.edit_outlined,
                  size: 13,
                  tooltip: 'Rename branch…',
                  onTap: chat.busy
                      ? null
                      : () async {
                          if (await renameBranch(context, chat, daemon)) {
                            onChanged?.call();
                          }
                        },
                ),
              ),
            ),
          ],
        ],
      ),
    ),
    if (wt != null)
      (
        'Base',
        Text(
          wt.base,
          style: NushiTheme.of(context)
              .code(NushiTheme.of(context).t.text, size: 12),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    if (offer && chat.fresh) ...[
      (
        'New worktree',
        SettingsSwitch(
          value: wt != null,
          run: can
              ? ({required on}) =>
                    daemon.moveChat(chat, chat.home, worktree: on)
              : null,
        ),
      ),
      // The switch makes a new one: the row only for those there.
      if (menu != null && menu.others.isNotEmpty) ('Worktree', menu),
    ] else if (menu != null)
      ('Worktree', menu),
  ];
}

/// Moves a chat without messages into a new worktree ([on]) or back to its
/// repository, as the switch above does. Not remembered: every new chat
/// starts in the folder itself
/// (2026-10-27; ADR 0016's third amendment).
void _switch(BuildContext context, ChatState chat, Daemon daemon, bool on) =>
    tryOrShow(context, () => daemon.moveChat(chat, chat.home, worktree: on));

/// Under the composer of a chat without messages, as in Claude Code: its
/// folder and, in a git repository, the "New worktree" switch as a chip.
class NewChatBar extends StatefulWidget {
  const new({required this.chat, required this.daemon, super.key});

  final ChatState chat;
  final Daemon daemon;

  @override
  State<NewChatBar> createState() => _NewChatBarState();
}

class _NewChatBarState extends State<NewChatBar> {
  ChatState get chat => widget.chat;
  Daemon get daemon => widget.daemon;

  /// The chat's folder as it stands: whether it's in git, and its
  /// worktrees, offered in the folder's menu. Until read, or outside git,
  /// no chip.
  late ChatChanges _changes = ChatChanges.of(daemon, chat)..follow();

  @override
  void didUpdateWidget(NewChatBar old) {
    super.didUpdateWidget(old);
    if (old.chat == widget.chat) return;
    _changes.unfollow();
    _changes = ChatChanges.of(daemon, chat)..follow();
  }

  @override
  void dispose() {
    _changes.unfollow();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _changes, builder: (context, _) => _bar());

  Widget _bar() {
    final git = _changes.span?.status.git ?? false;
    final worktrees = git
        ? _changes.branches?.worktrees ?? const <GitWorktree>[]
        : const <GitWorktree>[];
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final on = chat.worktree != null;
    final color = on ? t.accentInk : t.textSecondary;
    return Row(
      children: [
        Flexible(
          child: FolderButton(
            chat: chat,
            daemon: daemon,
            path: false,
            worktrees: worktrees,
          ),
        ),
        // Known a moment after the folder: it comes in, not pops.
        if (git)
          Enter.pop(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: on ? t.accentSoft : t.raised,
                borderRadius: BorderRadius.circular(NushiTheme.pill),
              ),
              child: Tap(
                onTap: chat.busy || chat.waiting
                    ? null
                    : () => _switch(context, chat, daemon, !on),
                radius: NushiTheme.pill,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                child: Row(
                  spacing: 4,
                  children: [
                    Icon(worktreeIcon, size: 12, color: color),
                    Text('New worktree', style: theme.ui(color, size: 12)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Asks before moving a chat with messages to a new worktree, then moves it.
Future<void> _confirmMove(
  BuildContext context,
  ChatState chat,
  Daemon daemon,
) async {
  final name = chat.home.split('/').last;
  final move = await confirm(
    context,
    'Move to a new worktree?',
    'It goes on in a new worktree of $name, on a new branch from the last '
        'commit. Uncommitted changes stay in $name: the worktree starts '
        'without them.',
    'Move',
  );
  if (move && context.mounted) {
    await tryOrShow(
      context,
      () => daemon.moveChat(chat, chat.home, worktree: true),
    );
  }
}

/// The Delete dialog's choices for a chat's worktree and branch, each on by
/// default only when nothing would be lost; forcing follows from the
/// warning shown. The branch goes only with the worktree (git keeps a
/// branch a worktree has checked out), and the worktree stays while another
/// chat works in it (the daemon refuses: WorktreePlan.others, API 92).
class WorktreeChoices extends StatelessWidget {
  const new({
    required this.plan,
    required this.remove,
    required this.branch,
    required this.onChanged,
    super.key,
  });

  final WorktreePlan plan;
  final bool remove;
  final bool branch;
  final void Function({required bool remove, required bool branch}) onChanged;

  /// The choices that start on for [plan]: (remove, branch).
  static (bool, bool) defaults(WorktreePlan plan) {
    final st = plan.state;
    final remove = plan.others.isEmpty && st.error.isEmpty && !st.needsForce;
    return (remove, remove && st.commits == 0 && !st.branchGone);
  }

  /// These choices for the request.
  static WorktreeChoice choice(
    WorktreePlan plan, {
    required bool remove,
    required bool branch,
  }) => WorktreeChoice(
    path: plan.worktree.path,
    removeWorktree: remove,
    forceWorktree: remove && plan.state.needsForce,
    deleteBranch: remove && branch,
    forceBranch: remove && branch && plan.state.commits > 0,
  );

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final wt = plan.worktree;
    final st = plan.state;
    final base = wt.base;
    Widget note(String text, {bool warn = false}) => Padding(
      padding: const EdgeInsets.only(left: 32, bottom: 2),
      child: Text(
        text,
        style: theme.ui(warn ? t.crashed : t.textMuted, size: 12),
      ),
    );
    Widget choice(
      String label,
      String what, {
      required bool value,
      required ValueChanged<bool>? onChanged,
    }) => Row(
      children: [
        Checkbox(
          value: value,
          visualDensity: VisualDensity.compact,
          onChanged: onChanged == null ? null : (v) => onChanged(v!),
        ),
        Text(label, style: theme.ui(onChanged == null ? t.textMuted : t.text)),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            what,
            overflow: TextOverflow.ellipsis,
            style: theme.code(t.textMuted, size: 11.5),
          ),
        ),
      ],
    );
    if (st.error.isNotEmpty) {
      return Text(
        'Its worktree ${tildePath(wt.path)} and branch ${wt.branch} stay: '
        'Nushi can’t tell what’s in them (${st.error}).',
        style: theme.ui(t.textSecondary),
      );
    }
    final changes = st.changed == 1 ? '1 file' : '${st.changed} files';
    final commits = st.commits == 1 ? '1 commit' : '${st.commits} commits';
    final others = plan.others;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        choice(
          'Remove the worktree',
          '.worktrees/${wt.path.split('/').last}',
          value: remove && others.isEmpty,
          onChanged: others.isNotEmpty
              ? null
              : (v) => onChanged(remove: v, branch: branch),
        ),
        if (others.isNotEmpty)
          note(
            '“${others.join('”, “')}” '
            '${others.length == 1 ? 'works' : 'work'} in it too, so it stays.',
          )
        else if (st.gone)
          note('Its folder was already removed outside Nushi.')
        else ...[
          if (st.changed > 0)
            note(
              '$changes with uncommitted or untracked changes would be lost.',
              warn: true,
            ),
          if (st.ignored > 0)
            note(
              '${st.ignoredFiles} (.env, build output…) would be lost.',
              warn: true,
            ),
        ],
        if (st.branchGone)
          note('Its branch ${wt.branch} was already deleted.')
        else ...[
          choice(
            'Delete the branch',
            wt.branch,
            value: remove && branch,
            onChanged: remove
                ? (v) => onChanged(remove: remove, branch: v)
                : null,
          ),
          if (!remove)
            note(
              'Only with the worktree: git won’t delete a checked-out branch.',
            )
          else if (st.commits > 0)
            note('$commits that $base doesn’t have would be lost.', warn: true)
          else
            note('$base has all of its commits.'),
        ],
      ],
    );
  }
}
