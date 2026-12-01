import 'package:flutter/material.dart';

import 'package:nushi/agent_mark.dart';
import 'package:nushi/agents.dart';
import 'package:nushi/controls.dart';
import 'package:nushi/disclosure.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/mcp_servers.dart';
import 'package:nushi/settings.dart';
import 'package:nushi/settings_rows.dart';
import 'package:nushi/theme/theme.dart';

/// One agent's part of Settings › MCP servers: a header a level above its
/// groups' titles (a chevron, the agent's mark and name, and a summary of
/// its servers at the row's end), then [body], its groups. With [foldable]
/// a click on the header folds or unfolds the body ([Disclosure]), the
/// header staying where it is, at the page's end too
/// ([SettingsPage.holdPlace]); which agents are folded is the app's
/// [mcpFolded]. Not [first], a hairline above it divides it from the agent
/// before. The summary is the same open or folded, so folding hides no
/// failure.
class McpAgent extends StatefulWidget {
  const new({
    required this.list,
    required this.body,
    super.key,
    this.first = false,
    this.foldable = true,
  });

  final McpServers list;
  final List<Widget> body;
  final bool first;
  final bool foldable;

  /// The header's height.
  static const height = 40.0;

  /// The room left of the header's chevron, and of a group's rows' dots.
  static const side = 10.0;

  @override
  State<McpAgent> createState() => _McpAgentState();
}

class _McpAgentState extends State<McpAgent> {
  /// The summary last known, shown while a later check runs, so the
  /// header doesn't blank on every Check again.
  McpSummary? _last;

  @override
  void didUpdateWidget(McpAgent old) {
    super.didUpdateWidget(old);
    if (old.list != widget.list) _last = null; // another folder's
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final list = widget.list;
    final agent = list.agent;
    final now = McpSummary.of(list);
    if (now != null) _last = now;
    final summary = now ?? _last;
    return ValueListenableBuilder(
      valueListenable: mcpFolded,
      builder: (context, folded, _) {
        final open = !widget.foldable || !folded.contains(agent);
        final header = Tap(
          onTap: widget.foldable
              ? () {
                  // Scrolled to its end, the page would shorten and
                  // move this header from under the pointer.
                  SettingsPage.holdPlace(context);
                  mcpFolded.toggle(agent);
                }
              : null,
          padding: const EdgeInsets.symmetric(horizontal: McpAgent.side),
          child: SizedBox(
            height: McpAgent.height,
            child: Row(
              children: [
                if (widget.foldable)
                  SizedBox(
                    width: 24,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TurnChevron(
                        open: open,
                        size: 15,
                        color: t.textSecondary,
                      ),
                    ),
                  ),
                AgentMark(agent, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    agentTitle(agent),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.ui(t.text, size: 15, weight: FontWeight.w600),
                  ),
                ),
                if (summary != null) ...[
                  const SizedBox(width: 12),
                  _SummaryRow(summary),
                ],
              ],
            ),
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.first) ...[
              const SizedBox(height: 12),
              Container(height: 1, color: t.line),
              const SizedBox(height: 12),
            ],
            Semantics(expanded: widget.foldable ? open : null, child: header),
            Disclosure(
              open: open,
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.body,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// What an agent's header says of its servers: how many it lists, how
/// many failed to connect or need a login, and whether the list or its
/// check failed.
@immutable
class McpSummary {
  const new({
    required this.count,
    this.failed = 0,
    this.needsLogin = 0,
    this.error = false,
  });

  final int count;
  final int failed;
  final int needsLogin;
  final bool error;

  /// [list]'s summary; null until its servers' states are known (before
  /// the list is read, and while a check runs on servers it hasn't said
  /// of yet), since a count then could be wrong: the plugins' servers and
  /// claude.ai's connectors come only with the check.
  static McpSummary? of(McpServers list) {
    if (!list.loaded) return null;
    final servers = list.servers;
    if (list.checking && servers.any((s) => s.state.isEmpty)) return null;
    bool used(McpServer s) => !s.untrusted && !s.off;
    return McpSummary(
      count: servers.length,
      failed: servers.where((s) => used(s) && s.state == 'failed').length,
      needsLogin: servers
          .where((s) => used(s) && s.state == 'needs_auth')
          .length,
      error: list.error.isNotEmpty,
    );
  }

  /// The count in words: "None" for no servers (unless the list failed,
  /// when there's nothing to count), else "1 server", "3 servers".
  String? get countWords => switch (count) {
    0 when error => null,
    0 => 'None',
    1 => '1 server',
    _ => '$count servers',
  };

  /// The problems, each in words and its state's tone, most urgent first.
  List<(String, NoteTone)> get problems => [
    if (error) ('Couldn’t check', NoteTone.crashed),
    if (failed > 0) ('$failed failed', NoteTone.crashed),
    if (needsLogin > 0)
      (
        needsLogin == 1 ? '1 needs login' : '$needsLogin need login',
        NoteTone.needs,
      ),
  ];

  @override
  bool operator ==(Object other) =>
      other is McpSummary &&
      other.count == count &&
      other.failed == failed &&
      other.needsLogin == needsLogin &&
      other.error == error;

  @override
  int get hashCode => Object.hash(count, failed, needsLogin, error);
}

/// A summary at a header's end: its count, muted, then each problem as a
/// pill in its state's ink.
class _SummaryRow extends StatelessWidget {
  const new(this.summary);

  final McpSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        if (summary.countWords case final words?)
          Text(words, style: theme.ui(theme.t.textMuted, size: 12)),
        for (final (words, tone) in summary.problems)
          NotePill(words, tone: tone),
      ],
    );
  }
}
