import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/status.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/motion/disclosure.dart';
import 'package:nushi/motion/slide_list.dart';
import 'package:nushi/sidebar/sidebar.dart';
import 'package:nushi/sidebar/sidebar_rows.dart' show Lifted;
import 'package:nushi/theme/theme.dart';

/// A group's header (a project's, Pinned's, a section's, a Date or Status
/// group's): a small muted label over its rows (ADR 0111), [lead] (an
/// agent's mark) before [title]; after it the chevron that collapses the
/// group ([onToggle]), quiet: it shows under the pointer, with the
/// keyboard's focus, and always while the group is [collapsed], when the
/// most urgent of its chats' states is one dot beside it; and [trailing]
/// at its end. As tall as a project's header with its + button, so all
/// match. A project's and a section's header also open [menu] on a
/// right-click and move their group when dragged ([drag]).
class GroupHeader extends StatefulWidget {
  const new({
    required this.title,
    required this.chats,
    required this.collapsed,
    required this.onToggle,
    super.key,
    this.lead,
    this.trailing,
    this.titleWidget,
    this.menu,
    this.filterMenu = true,
    this.drag,
  });

  final String title;
  final List<ChatState> chats;
  final bool collapsed;
  final VoidCallback onToggle;
  final Widget? lead;

  /// At its end, told whether it shows: under the pointer, or while it
  /// has the keyboard's focus.
  final Widget Function(bool shown)? trailing;

  /// In [title]'s place (a field to rename a section).
  final Widget? titleWidget;

  /// What a right-click opens, and whether it has `Menu`'s filter field.
  final List<MenuEntry>? menu;
  final bool filterMenu;

  /// What moves its group when it's dragged. Built with its type argument
  /// written (`HeaderDrag<_Moving>(…)`), so its data is checked against its
  /// list's drag where it's made rather than only when dragged.
  final HeaderDrag<Object>? drag;

  /// A group's name, as its header writes it.
  static TextStyle style(NushiTheme theme) =>
      theme.ui(theme.t.textMuted, size: 11.5, weight: FontWeight.w600);

  @override
  State<GroupHeader> createState() => _GroupHeaderState();
}

/// What moves a group by its header: [list]'s drag of [data], none while
/// not [enabled] (a section being renamed). Its feedback is the header's
/// title, lifted, as wide as the header.
final class HeaderDrag<T extends Object> {
  const new(this.list, this.data, {this.enabled = true});

  final ItemDrag<T> list;
  final T data;
  final bool enabled;

  Widget _draggable(String title, Widget child) => LayoutBuilder(
    builder: (context, box) => list.draggable(
      data: data,
      enabled: enabled,
      feedback: Lifted(title, width: box.maxWidth),
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.grab : MouseCursor.defer,
        child: child,
      ),
    ),
  );
}

class _GroupHeaderState extends State<GroupHeader> {
  bool _hover = false;
  bool _focus = false; // the chevron has the keyboard's focus
  bool _trailingFocus = false; // something in [trailing] has it

  @override
  Widget build(BuildContext context) {
    final menu = widget.menu;
    if (menu == null) return _dragged(_header(context));
    return Menu(
      entries: menu,
      filter: widget.filterMenu,
      builder: (context, open) => _dragged(
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapUp: (d) => open(d.localPosition),
          child: _header(context),
        ),
      ),
    );
  }

  Widget _dragged(Widget child) =>
      widget.drag?._draggable(widget.title, child) ?? child;

  Widget _header(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final collapsed = widget.collapsed;
    return MouseRegion(
      opaque: false,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Padding(
        // Its name starts where its rows' marks do.
        padding: const EdgeInsets.fromLTRB(
          Sidebar.start + Sidebar.rowPad,
          10,
          Sidebar.end + 2,
          0,
        ),
        child: SizedBox(
          height: 26,
          child: Row(
            children: [
              if (widget.lead case final lead?) ...[
                lead,
                const SizedBox(width: 6),
              ],
              // The name takes what the row leaves; the chevron follows it.
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child:
                          widget.titleWidget ??
                          Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GroupHeader.style(theme),
                          ),
                    ),
                    _chevron(t),
                    if (collapsed) _summary(),
                  ],
                ),
              ),
              if (widget.trailing case final trailing?)
                Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onFocusChange: (f) => setState(() => _trailingFocus = f),
                  child: trailing(_hover || _trailingFocus),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chevron(Tokens t) {
    final collapsed = widget.collapsed;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (f) => setState(() => _focus = f),
      child: Opacity(
        opacity: collapsed || _hover || _focus ? 1 : 0,
        child: IconTap.drawn(
          (size, color) =>
              TurnChevron(open: !collapsed, size: size, color: color),
          tooltip: collapsed ? 'Expand' : 'Collapse',
          size: 12,
          padding: 4,
          color: t.textMuted,
          onTap: widget.onToggle,
        ),
      ),
    );
  }

  /// The most urgent of its chats' states, while it's collapsed.
  Widget _summary() => ListenableBuilder(
    listenable: Listenable.merge([for (final c in widget.chats) c.look]),
    builder: (context, _) => switch (groupPhase(widget.chats)) {
      final phase? => Padding(
        padding: const EdgeInsets.only(left: 3),
        child: PhaseDot(phase),
      ),
      null => const SizedBox.shrink(),
    },
  );
}
