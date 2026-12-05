import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/new_chat.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/jira/jira_issue_parts.dart';
import 'package:nushi/jira/jira_view_parts.dart';
import 'package:nushi/theme/theme.dart';

/// The chats on issue [key] of [site], the newest first.
List<ChatState> chatsOn(Daemon daemon, String site, String key) =>
    daemon.chats.values
        .where((c) => c.jiraSite == site && c.jiraKey == key)
        .toList()
      ..sort((a, b) => b.created.compareTo(a.created));

/// Starts work on [issue] of [site] in [folder] (one to choose, when
/// null): the New chat dialog with the issue picked, a worktree on its
/// branch.
Future<void> startWork(
  BuildContext context,
  Daemon daemon,
  String site,
  JiraIssue issue,
  String? folder,
) async {
  final f = folder ?? await getDirectoryPath(confirmButtonText: 'Choose');
  if (f == null || !context.mounted) return;
  await newChat(context, daemon, f, issue: IssueChat.jira(site, issue));
}

/// The moves [issue]'s workflow allows now, asked of Jira, each moving it
/// (asking a screen's fields first), then [onMoved].
Future<List<MenuEntry>> issueMoves(
  BuildContext context,
  Daemon daemon,
  String site,
  JiraIssue issue, {
  required Future<void> Function() onMoved,
}) async {
  final r = await daemon.client.listJiraTransitions(
    ListJiraTransitionsRequest(site: site, key: issue.key),
  );
  Future<void> move(JiraTransition t) async {
    var values = <String, String>{};
    if (t.fields.isNotEmpty) {
      if (!context.mounted) return;
      final asked = await askFields(context, t);
      if (asked == null) return;
      values = asked;
    }
    await daemon.client.transitionJiraIssue(
      TransitionJiraIssueRequest(site: site, key: issue.key, transition: t.id)
        ..values.addAll(values),
    );
    await onMoved();
  }

  return [
    for (final t in r.transitions)
      MenuEntry(
        t.name,
        detail: t.to == t.name ? '' : '→ ${t.to}',
        checked: t.to == issue.status,
        // Its fields' dialog first, if it has one; then the move and the
        // issue read again, said past a moment, its error shown.
        onPick: () => move(t),
        guard: ('jira move', site, issue.key),
        running: 'Moving ${issue.key} to ${t.to}…',
      ),
  ];
}

/// The status, which opens the moves the workflow allows now (asked of
/// Jira as it opens): its state's ink on the state's soft fill, no outline
/// (ADR 0111). [quiet] (a list's rows): its fill only under the pointer or
/// with the focus.
class StatusMenu extends StatefulWidget {
  const new(this.issue, {required this.load, super.key, this.quiet = false});

  final JiraIssue issue;
  final Future<List<MenuEntry>> Function() load;
  final bool quiet;

  @override
  State<StatusMenu> createState() => _StatusMenuState();
}

class _StatusMenuState extends State<StatusMenu> {
  List<MenuEntry> _entries = const [MenuEntry('Loading…')];

  Future<void> _open(OpenMenu open) async {
    try {
      final entries = await widget.load();
      if (!mounted) return;
      setState(
        () => _entries = entries.isEmpty
            ? const [MenuEntry('No moves now')]
            : entries,
      );
    } on Object catch (e) {
      if (mounted) setState(() => _entries = [MenuEntry(errorText(e))]);
    }
    // Once the menu has its rows.
    WidgetsBinding.instance.addPostFrameCallback((_) => open());
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final color = statusColor(t, widget.issue.statusCategory);
    final soft = statusSoft(t, widget.issue.statusCategory);
    return Menu(
      entries: _entries,
      builder: (context, open) => Pressable(
        // Busy while the moves are read, then the menu opens with them.
        onTap: () => _open(open),
        tooltip: widget.quiet ? 'Move to another status' : '',
        builder: (context, look) => Container(
          // The issue's header keeps room around it, as before.
          margin: widget.quiet
              ? null
              : const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          padding: const EdgeInsets.fromLTRB(7, 2, 4, 2),
          decoration: BoxDecoration(
            color: look.hover
                ? Color.alphaBlend(look.pressed ? t.pressed : t.hover, soft)
                : widget.quiet && !look.focus
                ? null
                : soft,
            borderRadius: BorderRadius.circular(NushiTheme.control),
          ),
          foregroundDecoration: focusRing(t, look),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  widget.issue.status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.ui(color, size: 12, weight: FontWeight.w500),
                ),
              ),
              const SizedBox(width: 1),
              Icon(Icons.keyboard_arrow_down, size: 14, color: color),
            ],
          ),
        ),
      ),
    );
  }
}
