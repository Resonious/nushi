import 'package:nushi/agents/agent_mark.dart';
import 'package:nushi/agents/agents.dart';
import 'package:nushi/agents/mcp/mcp_servers.dart';
import 'package:nushi/agents/mcp/mcp_summary.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/motion/disclosure.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/settings/settings_rows.dart';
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
                // The name keeps its width; the summary gives way to it.
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: Text(
                    agentTitle(agent),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.ui(t.text, size: 15, weight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: summary == null ? null : McpSummaryRow(summary),
                  ),
                ),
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
