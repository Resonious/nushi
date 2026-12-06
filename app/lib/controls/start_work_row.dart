import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/keys.dart';

/// A row of a list of things to work on (the Jira view's tasks, the
/// GitHub view's inbox): its [cells] in a row that [onOpen]s it, and
/// Start work (a menu of [start]) in a slot of its own at the end, shown
/// on hover, on the selected row (⌘⏎ too: [StartWorkRowState.openStart])
/// and while its menu is open. A right-click has Start work, then [more].
class StartWorkRow extends StatefulWidget {
  const new({
    required this.selected,
    required this.onOpen,
    required this.start,
    required this.cells,
    super.key,
    this.more = const [],
    this.buttonPadding = 5,
    this.slotHeight,
  });

  final bool selected;
  final VoidCallback onOpen;

  /// Start work's menu: where the chat starts.
  final List<MenuEntry> start;

  /// What the row shows, left to right, before Start work's slot.
  final List<Widget> cells;

  /// The right-click menu's entries after Start work.
  final List<MenuEntry> more;

  /// Start work's button's padding (IconTap's own by default).
  final double buttonPadding;

  /// Start work's slot's height; null: the button's own.
  final double? slotHeight;

  @override
  State<StartWorkRow> createState() => StartWorkRowState();
}

/// A [StartWorkRow]'s state: its Start work menu opens from the view's ⌘⏎.
class StartWorkRowState extends State<StartWorkRow> {
  bool _hover = false;

  /// Start work's menu, opened by its button or [openStart].
  final _startMenu = MenuController();

  /// Opens Start work's menu by its button (⌘⏎ on the selected row,
  /// which always shows it).
  void openStart() {
    if (mounted && widget.selected) _startMenu.open();
  }

  /// Whether Start work's menu is open: its button is the menu's anchor,
  /// so it stays while it is, though the pointer has left the row for it.
  bool _starting = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hover = true),
    onExit: (_) => setState(() => _hover = false),
    child: Menu(
      entries: [
        MenuEntry('Start work', submenu: widget.start),
        ...widget.more,
      ],
      builder: (context, open) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Tap(
          selected: widget.selected,
          onTap: widget.onOpen,
          onSecondaryTapUp: (d) => open(d.localPosition),
          padding: const EdgeInsets.fromLTRB(8, 4, 2, 4),
          child: Row(
            children: [
              ...widget.cells,
              SizedBox(
                width: 30,
                height: widget.slotHeight,
                child: _hover || _starting || widget.selected
                    ? Align(
                        alignment: Alignment.centerRight,
                        child: _startButton(),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _startButton() => Menu(
    digits: true,
    controller: _startMenu,
    onOpen: () => setState(() => _starting = true),
    onClose: () {
      if (mounted) setState(() => _starting = false);
    },
    entries: widget.start,
    builder: (context, open) => IconTap(
      Icons.play_arrow_outlined,
      size: 15,
      padding: widget.buttonPadding,
      tooltip: widget.selected
          ? withKey('Start work', cmdEnterLabel)
          : 'Start work',
      onTap: open,
    ),
  );
}
