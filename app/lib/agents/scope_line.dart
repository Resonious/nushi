import 'dart:math';

import 'package:nushi/agents/agent_mark.dart';
import 'package:nushi/agents/agents.dart';
import 'package:nushi/controls/folder_button.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/text/text_width.dart';
import 'package:nushi/theme/theme.dart';

/// The line under a settings page's title that says what the whole page
/// shows (MCP servers', Skills'): "For [agent ▾] in [folder ▾]", each a
/// filled [MenuField] so it reads as a control, not as a caption, and the
/// words in the text's own colour, as part of it. With no [agent] it's
/// "In [folder ▾]" alone, the folder cut in its middle when short. With
/// one, it stays one line while the folder keeps its name and a few of its
/// path's letters ([FolderMenuField.leastWidth]); short of that the folder
/// goes to a second line, "In" capitalised as it starts it, both fields
/// starting at one x.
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

  static const _gap = 8.0;
  static const _between = 12.0;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final word = theme.ui(theme.t.text, size: 13);
    final folderField = FolderMenuField(daemon, folder, onShow: onFolder);
    Widget part(String label, Widget field, {double? width}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: width,
          child: Text(label, style: word),
        ),
        const SizedBox(width: _gap),
        Flexible(child: field),
      ],
    );
    final agent = this.agent;
    if (agent == null) return part('In', folderField);
    final agentField = AgentMenuField(
      agent,
      onPick: onAgent ?? (_) {},
      tooltip: agentTooltip,
    );
    return LayoutBuilder(
      builder: (context, box) {
        double w(String s) => textWidth(context, s, word);
        final one =
            w('For') +
                _gap +
                agentField.width(context) +
                _between +
                w('in') +
                _gap +
                folderField.leastWidth(context) <=
            box.maxWidth;
        if (one) {
          return Row(
            children: [
              Text('For', style: word),
              const SizedBox(width: _gap),
              agentField,
              const SizedBox(width: _between),
              Text('in', style: word),
              const SizedBox(width: _gap),
              Flexible(child: folderField),
            ],
          );
        }
        final label = max(w('For'), w('In'));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            part('For', agentField, width: label),
            part('In', folderField, width: label),
          ],
        );
      },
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

  static TextStyle _style(NushiTheme theme, ControlSize size) =>
      theme.ui(theme.t.text, size: size.text, weight: FontWeight.w500);

  static const _markGap = 6.0;

  /// How wide this field draws where [context] is, given room.
  double width(BuildContext context) {
    final size = ControlSize.of(context);
    final title = agentTitle(agent);
    return MenuField.chrome(size) +
        size.icon +
        _markGap +
        textWidth(
          context,
          title,
          _style(NushiTheme.of(context), size),
          merge: false,
        );
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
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
          const SizedBox(width: _markGap),
          Flexible(child: Text(agentTitle(agent), style: _style(theme, size))),
        ],
      ),
    );
  }
}
