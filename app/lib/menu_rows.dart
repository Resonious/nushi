part of 'menu.dart';

// A menu's long list under its filter field, and a row whose pick runs in
// the tap itself.

/// A long list under a field that takes the focus and narrows it by name
/// and description as you type. ↑ and ↓ move, Enter picks, Escape clears
/// the field, then closes the menu.
class _Filtered extends StatefulWidget {
  const new(this.entries, this.close, this.pick);

  final List<MenuEntry> entries;
  final VoidCallback close;
  final _Pick pick;

  @override
  State<_Filtered> createState() => _FilteredState();
}

class _FilteredState extends State<_Filtered> {
  final _text = TextEditingController();
  final GlobalKey<State<StatefulWidget>> _lit = GlobalKey();
  // The row Enter picks, of those shown: the current one at first.
  late int _at = max(0, _shown.indexWhere((e) => e.checked));

  /// Opens on the current row, wherever it is in a long list (a font
  /// among hundreds), in the middle of what shows.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_lit.currentContext case final c? when _at > 0) {
        Scrollable.ensureVisible(c, alignment: 0.5);
      }
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  List<MenuEntry> get _shown => [
    for (final e in widget.entries)
      if (e._pickable &&
          matchesWords('${e.label} ${e.detail} ${e.tooltip}', _text.text))
        e,
  ];

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final shown = _shown;
    return pickKey(
      e,
      count: shown.length,
      at: _at,
      move: (to, by) {
        setState(() => _at = to);
        revealRow(_lit, down: by > 0);
      },
      pick: () {
        widget.close();
        widget.pick(shown[_at]);
      },
      escape: _text.text.isEmpty
          ? null
          : () {
              _text.clear();
              setState(() => _at = 0);
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final shown = _shown;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Focus(
          onKeyEvent: _onKey,
          skipTraversal: true,
          child: TextField(
            controller: _text,
            autofocus: true,
            style: theme.ui(t.text),
            onChanged: (_) => setState(() => _at = 0),
            decoration: const InputDecoration(
              hintText: 'Filter',
              border: InputBorder.none,
              prefixIcon: Icon(Icons.search, size: 15),
              prefixIconConstraints: BoxConstraints(minWidth: 28),
            ),
          ),
        ),
        const Divider(height: 1),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: SingleChildScrollView(
            primary: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, e) in shown.indexed)
                  _row(
                    context,
                    e,
                    widget.close,
                    widget.pick,
                    icons: widget.entries.any((e) => e._hasIcon),
                    lit: i == _at,
                    key: i == _at ? _lit : null,
                  ),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text('No match', style: theme.ui(t.textMuted)),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A row whose pick runs in the tap itself ([MenuEntry.inTap]): as the
/// finger lifts where it went down, before Flutter's button, which runs its
/// own a frame later (and still does for the keyboard's Enter).
class _InTap extends StatefulWidget {
  const new({required this.onPick, required this.builder, super.key});

  final VoidCallback onPick;
  final Widget Function(VoidCallback onPressed) builder;

  @override
  State<_InTap> createState() => _InTapState();
}

class _InTapState extends State<_InTap> {
  Offset? _down;
  bool _ran = false;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      // Only a primary press picks, as Flutter's button has it: a
      // right-click on the row does nothing, and leaves Enter its pick.
      if (e.buttons != kPrimaryButton) {
        _down = null;
        return;
      }
      _down = e.position;
      _ran = false;
    },
    onPointerCancel: (_) => _down = null,
    onPointerUp: (e) {
      final down = _down;
      _down = null;
      if (down == null || (e.position - down).distance > kTouchSlop) return;
      _ran = true;
      widget.onPick();
    },
    child: widget.builder(() {
      if (!_ran) widget.onPick();
      _ran = false;
    }),
  );
}
