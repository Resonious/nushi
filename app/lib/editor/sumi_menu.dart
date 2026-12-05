import 'package:flutter/services.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/editor/source_menu.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:sumi/sumi.dart';

// The code view's right-click menu (issue 75): sumi places the caret as
// a text field does (decision 12) and reports the press (CodeTap); the
// app's Menu opens there with the read-only source's rows
// (SourceActions.entries), Cut and Paste only while the view can be
// written, and Fold all and Unfold all (spec C.1.3), each off while it has
// nothing to do, kept current while the menu is open. The view keeps the
// focus, so ⌘C copies with the menu open, and Esc closes it.

/// The right-click menu of the code view [builder] builds, over
/// [controller]'s text: [builder] is given what a secondary press calls
/// (`CodeText.onSecondaryTap`). [onFind] (a view with a find) adds Find….
class CodeTextMenu extends StatefulWidget {
  const new({
    required this.controller,
    required this.actions,
    required this.builder,
    super.key,
    this.onFind,
  });

  /// The view's text and selection.
  final CodeTextController controller;

  /// What the rows do with the file.
  final SourceActions actions;

  /// The view's find's open, when it has one.
  final VoidCallback? onFind;

  /// Builds the view, a secondary press calling `onSecondaryTap`.
  final Widget Function(
    BuildContext context,
    void Function(CodeTap tap) onSecondaryTap,
  )
  builder;

  /// Closes the menu above [context] when it is open; whether it was. An
  /// editable view takes Esc itself (`CodeText.onEscape`), so the key
  /// never reaches the menu's own handler: its Esc asks here first.
  static bool closeAbove(BuildContext context) {
    final menu = context.findAncestorStateOfType<_CodeTextMenuState>()?._menu;
    if (menu == null || !menu.isOpen) return false;
    menu.close();
    return true;
  }

  @override
  State<CodeTextMenu> createState() => _CodeTextMenuState();
}

class _CodeTextMenuState extends State<CodeTextMenu> {
  final _menu = MenuController();
  List<MenuEntry> _entries = const [];
  OpenMenu? _open;
  CodeTap? _tap; // the press the open menu's rows were worked out for

  @override
  void initState() {
    super.initState();
    _listen(widget.controller);
  }

  @override
  void didUpdateWidget(CodeTextMenu old) {
    super.didUpdateWidget(old);
    if (identical(old.controller, widget.controller)) return;
    _unlisten(old.controller);
    _listen(widget.controller);
  }

  @override
  void dispose() {
    _unlisten(widget.controller);
    super.dispose();
  }

  void _listen(CodeTextController c) {
    c.foldRangesListenable.addListener(_foldsMoved);
    c.updates.addListener(_updated);
  }

  void _unlisten(CodeTextController c) {
    c.foldRangesListenable.removeListener(_foldsMoved);
    c.updates.removeListener(_updated);
  }

  void _updated() {
    if (widget.controller.updates.value?.foldsChanged ?? false) _foldsMoved();
  }

  /// A scan landing or a fold changing while the menu is open: its Fold
  /// all and Unfold all say what they can do now. Nothing while shut.
  void _foldsMoved() {
    final tap = _tap;
    if (tap == null || !_menu.isOpen || !mounted) return;
    setState(() => _entries = _rowsAt(tap));
  }

  /// The rows for a press on [tap]'s line: the selection's text and first
  /// line (Select All's is line 1), else the line pressed.
  List<MenuEntry> _rowsAt(CodeTap tap) {
    final c = widget.controller;
    final selected = c.selectedText;
    final doc = c.document;
    final first = selected.isEmpty
        ? null
        : doc.lineAt(c.selection.primary.start) + 1;
    final writable = !c.readOnly;
    return widget.actions.entries(
      context,
      selected: selected,
      first: first,
      clicked: tap.line + 1,
      onFind: widget.onFind,
      editing: writable,
      onCut: writable ? c.cut : null,
      onPaste: writable ? c.paste : null,
      folds: [
        MenuEntry('Fold all', onPick: c.canFoldAll ? c.foldAll : null),
        MenuEntry('Unfold all', onPick: c.folds.isEmpty ? null : c.unfoldAll),
      ],
    );
  }

  void _secondaryTap(CodeTap tap) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !mounted) return;
    setState(() => _entries = _rowsAt(_tap = tap));
    _open?.call(box.globalToLocal(tap.global));
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent ||
        e.logicalKey != LogicalKeyboardKey.escape ||
        !_menu.isOpen) {
      return KeyEventResult.ignored;
    }
    _menu.close();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: _key,
    child: Menu(
      controller: _menu,
      entries: _entries,
      filter: false,
      keepFocus: true,
      builder: (context, open) {
        _open = open;
        return widget.builder(context, _secondaryTap);
      },
    ),
  );
}
