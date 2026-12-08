import 'package:nushi/agents/agent_mark.dart';
import 'package:nushi/agents/agents.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/text/text_width.dart';
import 'package:nushi/theme/theme.dart';

/// The agents installed on this machine (their CLI found, `Agent.path`),
/// in the daemon's order, with [chosen] among them where it isn't: the
/// tabs a page of one agent's things offers (Settings › Skills).
List<String> installedAgents(String chosen) => [
  for (final a in knownAgents.values)
    if (a.path.isNotEmpty || a.name == chosen) a.name,
  if (!knownAgents.containsKey(chosen)) chosen,
];

/// Which of tabs [widths] wide show in [room], by index, when a last
/// More tab [more] wide holds the rest, each [gap] apart: all where all
/// fit; else as many as fit from the first, with More, and [keep] (a tab
/// picked from More) in the last place where it isn't among them. Short of
/// room even for [keep] and More, [keep] alone (its label cut).
List<int> foldTabs(
  List<double> widths,
  double room, {
  required double more,
  required double gap,
  int? keep,
}) {
  double span(Iterable<int> shown, {bool withMore = true}) {
    var w = withMore ? more : -gap;
    for (final i in shown) {
      w += widths[i] + gap;
    }
    return w;
  }

  final all = [for (var i = 0; i < widths.length; i++) i];
  if (span(all, withMore: false) <= room) return all;
  final shown = <int>[];
  while (shown.length < widths.length &&
      span([...shown, shown.length]) <= room) {
    shown.add(shown.length);
  }
  if (keep == null || shown.contains(keep)) return shown;
  while (shown.isNotEmpty && span([...shown, keep]) > room) {
    shown.removeLast();
  }
  return [...shown, keep];
}

/// The agents a page can show as tabs on one track (Settings › Skills'),
/// each its mark and name; the [value]'s raised on the track's fill, its
/// mark in the agent's colour, its name in the text's own at medium
/// weight, the others muted. One press picks. A tab is as wide as its
/// name sets at medium weight, picked or not, so only the fill changes.
/// Each tab takes the keyboard's focus, Enter and Space pick it, as
/// [Segmented]'s segments do. Where they don't all fit, the last fold into
/// a More tab whose menu offers them, [value] always shown: one picked
/// from More takes the last place and keeps it while another shown tab is
/// picked, so the row only changes on a pick from the menu.
class AgentTabs extends StatefulWidget {
  const new({
    required this.agents,
    required this.value,
    required this.onPick,
    super.key,
  });

  final List<String> agents;
  final String value;
  final ValueChanged<String> onPick;

  /// The track's padding around its tabs.
  static const pad = 3.0;

  /// The room between two tabs.
  static const gap = 2.0;
  static const _ends = 10.0;
  static const _markGap = 6.0;
  static const _caret = 14.0;
  static const _caretGap = 2.0;
  static const _moreEnd = 6.0;
  static const moreLabel = 'More';

  static TextStyle _label(
    NushiTheme theme,
    Color color, {
    bool picked = true,
  }) => theme.ui(
    color,
    size: ControlSize.regular.text,
    weight: picked ? FontWeight.w500 : FontWeight.w400,
  );

  /// How wide [agent]'s tab draws where [context] is.
  static double tabWidth(BuildContext context, String agent) {
    final theme = NushiTheme.of(context);
    return 2 * _ends +
        ControlSize.regular.icon +
        _markGap +
        textWidth(context, agentTitle(agent), _label(theme, theme.t.text));
  }

  /// How wide the More tab draws where [context] is.
  static double moreWidth(BuildContext context) {
    final theme = NushiTheme.of(context);
    return AgentTabs._ends +
        textWidth(
          context,
          moreLabel,
          _label(theme, theme.t.text, picked: false),
        ) +
        _caretGap +
        _caret +
        _moreEnd;
  }

  @override
  State<AgentTabs> createState() => _AgentTabsState();
}

class _AgentTabsState extends State<AgentTabs> {
  /// The agent last picked from More, which keeps the last place.
  String? _kept;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final agents = widget.agents;
      final widths = [for (final a in agents) AgentTabs.tabWidth(context, a)];
      final room = box.maxWidth - 2 * AgentTabs.pad;
      List<int> fold(String? keep) => foldTabs(
        widths,
        room,
        more: AgentTabs.moreWidth(context),
        gap: AgentTabs.gap,
        keep: keep == null ? null : agents.indexOf(keep),
      );
      final kept = agents.contains(_kept) ? _kept : null;
      var shown = fold(kept);
      final picked = agents.indexOf(widget.value);
      if (picked >= 0 && !shown.contains(picked)) {
        _kept = widget.value;
        shown = fold(widget.value);
      }
      final hidden = [
        for (final (i, a) in agents.indexed)
          if (!shown.contains(i)) a,
      ];
      final t = NushiTheme.of(context).t;
      const scale = ControlSize.regular;
      Widget tab(int i) => _Tab(
        agents[i],
        picked: agents[i] == widget.value,
        onTap: () => widget.onPick(agents[i]),
      );
      return Align(
        alignment: Alignment.centerLeft,
        child: Container(
          height: scale.height,
          padding: const EdgeInsets.all(AgentTabs.pad),
          decoration: BoxDecoration(
            color: t.raised,
            borderRadius: BorderRadius.circular(scale.radius),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AgentTabs.gap,
            children: [
              for (final i in shown)
                // Each as wide as its name; only one alone beside More,
                // short of room for both, is cut.
                if (shown.length == 1) Flexible(child: tab(i)) else tab(i),
              if (hidden.isNotEmpty)
                _More(
                  hidden,
                  onPick: (a) {
                    setState(() => _kept = a);
                    widget.onPick(a);
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

BorderRadius _corners() => BorderRadius.circular(
  NushiTheme.inner(ControlSize.regular.radius, AgentTabs.pad),
);

/// One agent's tab: its mark and name, raised on the track while [picked].
class _Tab extends StatelessWidget {
  const new(this.agent, {required this.picked, required this.onTap});

  final String agent;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final title = agentTitle(agent);
    final corners = _corners();
    return Semantics(
      selected: picked,
      child: Pressable(
        onTap: onTap,
        builder: (context, look) => Container(
          padding: const EdgeInsets.symmetric(horizontal: AgentTabs._ends),
          decoration: BoxDecoration(
            color: picked
                ? t.segment
                : look.hover
                ? (look.pressed ? t.pressed : t.hover)
                : null,
            borderRadius: corners,
            boxShadow: [
              if (picked)
                BoxShadow(
                  color: t.shadow,
                  blurRadius: 2,
                  offset: const Offset(0, 1),
                ),
            ],
          ),
          foregroundDecoration: focusRing(t, look, radius: corners),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Picked, in its own colours; else one muted ink.
              AgentMark(
                agent,
                size: ControlSize.regular.icon,
                ink: t.text,
                color: picked
                    ? null
                    : look.hover
                    ? t.textSecondary
                    : t.textMuted,
              ),
              const SizedBox(width: AgentTabs._markGap),
              // As wide as the name at medium weight, picked or not.
              Flexible(
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    // Room only: drawn by nothing, read by no one.
                    Visibility.maintain(
                      visible: false,
                      child: ExcludeSemantics(
                        child: RichText(
                          maxLines: 1,
                          textScaler: MediaQuery.textScalerOf(context),
                          // Set as the Text over it is.
                          text: TextSpan(
                            text: title,
                            style: DefaultTextStyle.of(context).style
                                .merge(AgentTabs._label(theme, t.text)),
                          ),
                        ),
                      ),
                    ),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AgentTabs._label(
                        theme,
                        picked || look.hover ? t.text : t.textSecondary,
                        picked: picked,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The last tab, More and its chevron, whose menu offers the [agents]
/// that don't fit; tinted while its menu is open.
class _More extends StatefulWidget {
  const new(this.agents, {required this.onPick});

  final List<String> agents;
  final ValueChanged<String> onPick;

  @override
  State<_More> createState() => _MoreState();
}

class _MoreState extends State<_More> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final corners = _corners();
    return Menu(
      onOpen: () => setState(() => _open = true),
      onClose: () => setState(() => _open = false),
      entries: [
        for (final a in widget.agents)
          MenuEntry(
            agentTitle(a),
            mark: AgentMark(a, size: 16),
            onPick: () => widget.onPick(a),
          ),
      ],
      builder: (context, open) => Pressable(
        onTap: open,
        builder: (context, look) {
          final ink = _open || look.hover ? t.text : t.textSecondary;
          return Container(
            padding: const EdgeInsets.only(
              left: AgentTabs._ends,
              right: AgentTabs._moreEnd,
            ),
            decoration: BoxDecoration(
              color: _open
                  ? t.pressed
                  : look.hover
                  ? (look.pressed ? t.pressed : t.hover)
                  : null,
              borderRadius: corners,
            ),
            foregroundDecoration: focusRing(t, look, radius: corners),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: AgentTabs._caretGap,
              children: [
                Text(
                  AgentTabs.moreLabel,
                  maxLines: 1,
                  style: AgentTabs._label(theme, ink, picked: false),
                ),
                Icon(
                  Icons.keyboard_arrow_down,
                  size: AgentTabs._caret,
                  color: ink,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
