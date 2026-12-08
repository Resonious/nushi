import 'dart:math';

import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/text/text_width.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/worktrees/related_worktrees.dart';

/// The least of a gone worktree's name the menu's label keeps beside how
/// it went.
const double _nameLeast = 60;

/// The switcher's name for what the chat itself runs in.
const _ownFolder = "Chat's folder";

/// The Changes bar's pick of what the view shows: [chat]'s folder or a
/// related worktree, at most [width] wide. A menu, not tabs (ADR 0071):
/// there can be many, and long-named.
class WorktreeMenu extends StatelessWidget {
  const new(this.chat, {required this.width, super.key});

  final ChatState chat;
  final double width;

  @override
  Widget build(BuildContext context) {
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
