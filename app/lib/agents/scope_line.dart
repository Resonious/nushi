import 'package:nushi/agents/agent_mark.dart';
import 'package:nushi/agents/agents.dart';
import 'package:nushi/controls/folder_button.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/theme.dart';

/// The line under a settings page's title that says what the whole page
/// shows (MCP servers', Skills'): "For [agent ▾] in [folder ▾]", each a
/// filled [MenuField] so it reads as a control, not as a caption. With no
/// [agent] it's "In [folder ▾]" alone. Short of room, the folder goes to
/// a second row rather than either field being cut.
class ScopeLine extends StatelessWidget {
  const new({
    required this.daemon,
    required this.folder,
    required this.onFolder,
    super.key,
    this.agent,
    this.onAgent,
    this.agentTooltip = '',
  });

  final Daemon daemon;
  final String folder;
  final ValueChanged<String> onFolder;

  /// The agent picked (its name); null: the page is every agent's.
  final String? agent;
  final ValueChanged<String>? onAgent;
  final String agentTooltip;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final word = theme.ui(theme.t.textSecondary, size: 13);
    Widget part(String label, Widget field) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: word),
        const SizedBox(width: 8),
        Flexible(child: field),
      ],
    );
    final agent = this.agent;
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (agent != null)
          part(
            'For',
            AgentMenuField(
              agent,
              onPick: onAgent ?? (_) {},
              tooltip: agentTooltip,
            ),
          ),
        part(
          agent == null ? 'In' : 'in',
          FolderMenuField(daemon, folder, onShow: onFolder),
        ),
      ],
    );
  }
}

/// The agent a page shows: its mark and name in a [MenuField], a menu of
/// the agents the daemon knows.
class AgentMenuField extends StatelessWidget {
  const new(this.agent, {required this.onPick, super.key, this.tooltip = ''});

  final String agent;
  final ValueChanged<String> onPick;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final size = ControlSize.of(context);
    return MenuField(
      tooltip: tooltip,
      entries: [
        for (final a in knownAgents.values)
          MenuEntry(
            a.title,
            checked: a.name == agent,
            onPick: () => onPick(a.name),
          ),
      ],
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AgentMark(agent, size: size.icon),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              agentTitle(agent),
              style: theme.ui(t.text, size: size.text, weight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}
