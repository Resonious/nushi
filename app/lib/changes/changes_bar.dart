import 'dart:math';

import 'package:nushi/changes/changes_span.dart';
import 'package:nushi/changes/diff_box.dart' show oneColumnBelow;
import 'package:nushi/changes/review.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/send_where.dart';
import 'package:nushi/motion/spinner.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/text/line_counts.dart';
import 'package:nushi/text/plain_text.dart';
import 'package:nushi/text/text_width.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/worktrees/related_worktrees.dart';

/// From this wide the Changes bar has the bar's gaps and gutters.
const double _roomyFrom = 560;

/// How wide the Changes bar must be beside the worktrees' menu for its long
/// labels (the files' line and counts, Send to agent's, Changed: Reload),
/// and for the bar's gaps and gutters with its short ones, with Send to
/// agent ([send], with its ▾ when [split]) and Changed ([changed]) beside
/// it: each part at its largest, the menu still readable
/// (related_worktree_comments_test).
({double long, double plain, double roomy}) _needs({
  required bool send,
  required bool split,
  required bool changed,
  required bool push,
}) => (
  long:
      640 +
      (send ? 170 : 0) +
      (split ? 20 : 0) +
      (changed ? 110 : 0) +
      (push ? 125 : 0),
  // Without the menu: the scopes, the files' line and the buttons take
  // about 380, Send to agent's long label 160 (its ▾ 20 more, its arrow
  // gone) and Changed: Reload 110.
  // Push takes about 125 with its gap (its widest label's width, which
  // it keeps).
  plain:
      380 +
      (send ? 160 : 0) +
      (split ? 20 : 0) +
      (changed ? 110 : 0) +
      (push ? 125 : 0),
  roomy: max(
    _roomyFrom,
    480 +
        (send ? 90 : 0) +
        (split ? 40 : 0) +
        (changed ? 60 : 0) +
        (push ? 80 : 0),
  ),
);

/// The file list's least width, beside the diff.
const double changesFilesLeast = 180;

/// The least of a gone worktree's name the menu's label keeps beside how
/// it went.
const double _nameLeast = 60;

/// The switcher's name for what the chat itself runs in.
const _ownFolder = "Chat's folder";

/// The Changes view's bar: the related worktrees' menu, the [scopes] as a
/// filled control ([scope] picked; ADR 0111), the [files]' count and
/// lines, Changed when the worktree shown is [behind] what was read, Send
/// to agent, [push] (the chat's own branch's Push), and the list's tree
/// or list, the diff side by side or unified, and Reload ([onAgain], off
/// while [reloading]). [stale] what's
/// shown is dimmed under a spinner.
class ChangesBar extends StatelessWidget {
  const new({
    required this.chat,
    required this.scopes,
    required this.scope,
    required this.files,
    required this.stale,
    required this.behind,
    required this.reloading,
    required this.onAgain,
    this.push,
    super.key,
  });

  final ChatState chat;
  final List<Scope> scopes;
  final Scope scope;
  final List<FileChange> files;
  final bool stale;
  final bool behind;
  final bool reloading;
  final VoidCallback onAgain;

  /// The chat's own branch's Push, given whether the bar is short.
  final Widget Function({required bool short})? push;

  /// The bar's height.
  static const height = 44.0;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final related = chat.related;
    final worktree = related.shown;
    final n = files.length;
    return ListenableBuilder(
      listenable: Listenable.merge([reviews, chat, chat.side]),
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          final unsent = unsentComments(chat.id).length;
          final menu = related.list.isNotEmpty;
          // With a side chat, Send to agent has a ▾ (send_where.dart).
          final split = unsent > 0 && chat.side.value != null;
          final needs = _needs(
            send: unsent > 0,
            split: split,
            changed: behind,
            push: push != null,
          );
          // Short labels while the long ones don't fit, beside the
          // worktrees' menu or in a narrow window's pane: the list under
          // it shows the files.
          final short = box.maxWidth < (menu ? needs.long : needs.plain);
          // The bar's gaps and gutters while the row has room for them; a
          // narrow window's Send to agent needs it (ADR 0072).
          final roomy = box.maxWidth >= (short ? needs.roomy : _roomyFrom);
          // Narrow, the gaps give the ▾ its room.
          final gap = roomy
              ? NushiTheme.barGap
              : split
              ? 8.0
              : 10.0;
          final counts = LineCounts(
            files.fold(0, (n, f) => n + f.added),
            files.fold(0, (n, f) => n + f.removed),
            zeros: false,
            lead: ' ',
          );
          // No line under it: the diff's block and the list start under
          // it (ADR 0111). Its ends are the header's, 12 from the pane's
          // edge, where there's room.
          return Container(
            height: ChangesBar.height,
            padding: roomy
                ? const EdgeInsets.symmetric(horizontal: 12)
                : const EdgeInsets.only(left: 8, right: 6),
            // Narrow, the bar is dense: its controls compact (ADR 0122).
            child: ControlScale(
              size: roomy ? ControlSize.regular : ControlSize.compact,
              child: Row(
                spacing: gap,
                children: [
                  Expanded(
                    child: Row(
                      spacing: gap,
                      children: [
                        // Flexible in a row of its own
                        // (docs/agents/testing.md's Renders): it takes
                        // what the rest leaves, its name cut short, so the
                        // bar's buttons stay at its edge.
                        if (menu)
                          Flexible(child: _worktreeMenu(roomy ? 220 : 120)),
                        if (scopes.length > 1)
                          Segmented(
                            value: scope,
                            segments: [for (final s in scopes) (s, s.label)],
                            onChanged: (s) => worktree == null
                                ? chat.scope = s.name
                                : related.pickScope(s.name),
                          ),
                        if (stale)
                          const SizedBox.square(
                            dimension: 12,
                            child: Spinner(),
                          ),
                        if (n > 0 && !short)
                          Text(
                            counted(n, 'file'),
                            style: theme.ui(t.textSecondary, size: 12),
                          ),
                        // Whole beside the menu, which gives way first; cut
                        // short without one.
                        if (!short && menu)
                          counts
                        else if (!short)
                          Flexible(child: counts),
                      ],
                    ),
                  ),
                  if (behind)
                    tooltip(
                      context,
                      'It changed since this was read: Reload shows it',
                      Text(
                        short ? 'Changed' : 'Changed: Reload',
                        style: theme.ui(t.textSecondary, size: 12),
                      ),
                    ),
                  // As the Pull request tab's Send to agent: reply cards in the
                  // chat's box, to go with the next message; a related
                  // worktree's too, naming it (ADR 0081). With a side chat,
                  // a ▾ offers its box too (send_where.dart).
                  if (unsent > 0)
                    _send(
                      context,
                      unsent,
                      short: short,
                      // Beside the menu, its ▾ takes the count's room.
                      bare: short && split && menu,
                    ),
                  ?push?.call(short: short),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    // Closer in a narrow bar: the scopes' control is a few
                    // points wider than the tabs it replaced.
                    spacing: roomy ? NushiTheme.iconGap : 6,
                    children: [
                      ValueListenableBuilder(
                        valueListenable: changesFlat,
                        builder: (context, flat, _) => IconTap(
                          flat ? Icons.account_tree_outlined : Icons.list,
                          tooltip: flat ? 'Show as a tree' : 'Show as a list',
                          size: 15,
                          onTap: () => changesFlat.value = !flat,
                        ),
                      ),
                      // Side by side or unified, for every diff (ADR 0107). In
                      // a view too narrow for a diff of two panes beside the
                      // list at its least width it would change nothing here;
                      // a wider list may still leave the diff one column.
                      if (box.maxWidth >= changesFilesLeast + oneColumnBelow)
                        ValueListenableBuilder(
                          valueListenable: diffUnified,
                          builder: (context, unified, _) => IconTap(
                            unified
                                ? Icons.vertical_split_outlined
                                : Icons.view_agenda_outlined,
                            tooltip: unified
                                ? 'Show side by side'
                                : 'Show unified',
                            size: 15,
                            onTap: () => diffUnified.value = !unified,
                          ),
                        ),
                      IconTap(
                        Icons.refresh,
                        tooltip: 'Reload',
                        size: 15,
                        onTap: reloading ? null : onAgain,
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

  /// Send to agent ([unsent] comments): the chat's box, and while the chat
  /// has a side chat a ▾ of Send to chat and Send to side chat. [short]
  /// reads Send and the count, [bare] Send alone.
  Widget _send(
    BuildContext context,
    int unsent, {
    required bool short,
    required bool bare,
  }) {
    final label = bare
        ? 'Send'
        : short
        ? 'Send ($unsent)'
        : 'Send to agent ($unsent)';
    final tip =
        "${short ? 'Send to agent: each' : 'Each'} comment as a reply card "
        "in the chat's box, to send with your next message";
    void send(SendTo to) => sendReview(context, chat, to);
    final off = chat.archived || chat.sessionGone;
    return sendSplit(
      side: chat.side.value != null,
      label: label,
      tooltip: tip,
      onSend: off ? null : send,
      button: Button(
        label: label,
        icon: short ? null : Icons.subdirectory_arrow_right,
        kind: ButtonKind.primary,
        tooltip: tip,
        onPressed: off ? null : () => send(SendTo.chat),
      ),
    );
  }

  /// Picks what the view shows: the chat's folder or a related worktree.
  /// A menu, not tabs (ADR 0071): there can be many, and long-named.
  Widget _worktreeMenu(double width) {
    final related = chat.related;
    final picked = related.picked;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: MenuField(
        compact: true,
        tooltip: picked == null
            ? 'Show a related worktree'
            : "Nushi doesn't stage or commit here; comments go to the "
                  "chat's agent",
        label: switch (picked) {
          null => const Text(_ownFolder),
          // Gone, it's muted as its widget row is, and says how it went
          // after its name, as the pull request's picker sets its parts.
          // The word is never cut: the name is, and in a narrow bar's
          // menu the word is the short one, so some of the name shows.
          final w when w.state != 'present' => LayoutBuilder(
            builder: (context, box) {
              final theme = NushiTheme.of(context);
              final muted = theme.ui(theme.t.textMuted, size: 12);
              double widthOf(String s) =>
                  textWidth(context, s, muted, merge: false);

              var end = worktreeEnd(w);
              if (box.maxWidth - widthOf(end) < _nameLeast) end = 'Removed';
              return Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: max(0, box.maxWidth - widthOf(end) - 6),
                    ),
                    child: Text(
                      worktreeName(w),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                  ),
                  Flexible(
                    child: Text(
                      end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                  ),
                ],
              );
            },
          ),
          final w => Text(worktreeName(w)),
        },
        entries: [
          MenuEntry(
            _ownFolder,
            checked: picked == null,
            onPick: () => related.pick(null),
          ),
          const MenuEntry.heading('Related worktrees'),
          for (final w in related.ordered)
            if (related.keyOf(w) case final key?) // each is: of the list
              MenuEntry(
                worktreeName(w),
                detail: worktreeEnd(w),
                muted: w.state != 'present',
                checked: key == related.shown,
                onPick: () => related.pick(key),
              ),
        ],
      ),
    );
  }
}
