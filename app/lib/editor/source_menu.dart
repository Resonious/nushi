import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:nushi/actions/app_actions.dart' show findKey;
import 'package:nushi/changes/review.dart' show linesWord, quotedLines;
import 'package:nushi/composer/replies.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/keys.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/preview/preview_path.dart' show copiedPath;
import 'package:nushi/window/beside.dart' show Beside;

// The right-click menu in a file's source in the Files pane (issue 75), as
// an editor has one: Copy, Copy path with the line, Quote in reply, Find
// where the view has it, Blame where the file has it, and the file shown
// in the file manager or opened in the default text editor.

/// What a file's source in the Files pane offers on its right-click menu,
/// past what its text does itself: the file ([path], as its tab names it,
/// and the chat's [folder], which a copied path is relative to), a quote
/// of its lines as a reply card in the chat's box ([onQuote], while
/// [quotable] says the box is there), showing it in the file manager
/// ([onReveal]), opening it in the default text editor ([onOpen]) and its
/// Blame's row ([blame]).
class SourceActions {
  const new({
    required this.folder,
    required this.path,
    required this.onQuote,
    required this.onReveal,
    required this.onOpen,
    this.blame,
    this.quotable,
  });

  final String folder;
  final String path;

  /// Puts a card in the chat's box; false when it was there already.
  final bool Function(Reply reply) onQuote;

  /// Whether a quote has a box to go to now: none in an archived chat or
  /// one whose session is gone, as the transcript offers no Reply there.
  /// Null: always.
  final bool Function()? quotable;

  final VoidCallback onReveal;
  final VoidCallback onOpen;

  /// The row turning the file's Blame on or off, worked out as the menu
  /// opens (its words say which); where the file has no Blame, it or its
  /// row is null and the menu has none.
  final MenuEntry? Function()? blame;

  /// Whether Quote in reply and Reply are offered now ([quotable]).
  bool get quotes => quotable?.call() ?? true;

  /// The path a Copy path copies for [line] (from 1): the path line's
  /// copy ([copiedPath]) and the line, as `docs/a.md:12`.
  String pathAt(int line) => '${copiedPath(folder, path)}:$line';

  /// Puts [reply] in the chat's box ([onQuote]): the Quote in reply row's
  /// card, and the Reply box's. The file stays in sight, to quote more of
  /// it; from a Files pane that hides the box (expanded, or lying over
  /// the chat in a narrow window), a toast says where it went, or that
  /// the same card was there already.
  void quote(BuildContext context, Reply reply) {
    final added = onQuote(reply);
    if (Beside.hidesMainOf(context)) {
      showToast(
        Toasts.maybeOf(context),
        added ? 'Added to your message' : 'Already in your message',
      );
    }
  }

  /// [text], the lines from [first] (from 1), as a reply card quotes a
  /// file's lines: the path, the lines, their text in a fence.
  Reply quoteOf(String text, int first) {
    final lines = text.endsWith('\n')
        ? text.substring(0, text.length - 1)
        : text;
    final last = first + '\n'.allMatches(lines).length;
    return (
      quote: quotedLines(
        copiedPath(folder, path),
        linesWord(first, last),
        lines,
      ),
      text: '',
      from: '',
    );
  }

  /// The menu's rows for a right-click on line [clicked] (from 1), with
  /// [selected] the selection's text and [first] its first line (null with
  /// none). Copy and Quote in reply want a selection, Quote in reply
  /// [quotes] too; Copy path takes its first line, else the clicked one.
  /// [onFind] (the editor's) adds Find;
  /// [onCut] and [onPaste] (an editor that can be written) Cut and Paste;
  /// [folds] (the code view's Fold all and Unfold all) a group after Find,
  /// which ends with the file's [blame] row, the view's to switch too.
  List<MenuEntry> entries(
    BuildContext context, {
    required String selected,
    required int? first,
    required int clicked,
    VoidCallback? onFind,
    VoidCallback? onCut,
    VoidCallback? onPaste,
    bool editing = false,
    List<MenuEntry> folds = const [],
  }) {
    final some = selected.isNotEmpty && first != null;
    final blame = this.blame?.call();
    return [
      if (editing)
        MenuEntry(
          'Cut',
          shortcut: cmdLabel(LogicalKeyboardKey.keyX),
          onPick: some ? onCut : null,
        ),
      MenuEntry(
        'Copy',
        shortcut: cmdLabel(LogicalKeyboardKey.keyC),
        onPick: some
            ? () => Clipboard.setData(ClipboardData(text: selected))
            : null,
        running: '',
      ),
      if (editing)
        MenuEntry(
          'Paste',
          shortcut: cmdLabel(LogicalKeyboardKey.keyV),
          onPick: onPaste,
        ),
      MenuEntry(
        'Copy path',
        running: '',
        onPick: () => tryOrShow(context, () async {
          await Clipboard.setData(
            ClipboardData(text: pathAt(some ? first : clicked)),
          );
          if (context.mounted) showToast(Toasts.maybeOf(context), 'Copied');
        }),
      ),
      MenuEntry(
        'Quote in reply',
        onPick: some && quotes
            ? () => quote(context, quoteOf(selected, first))
            : null,
      ),
      if (onFind != null) ...[
        MenuEntry.divider,
        MenuEntry('Find…', shortcut: keyLabel(findKey), onPick: onFind),
      ],
      if (folds.isNotEmpty || blame != null) ...[
        MenuEntry.divider,
        ...folds,
        ?blame,
      ],
      MenuEntry.divider,
      MenuEntry(conventions.reveal, onPick: onReveal, running: ''),
      MenuEntry('Open in your editor', onPick: onOpen, running: ''),
    ];
  }
}

/// Opens the app's [Menu] where [child] is right-clicked, its rows worked
/// out at the press ([entries], given where it was, on the screen): the
/// press is this menu's alone, so the text under it keeps its selection
/// (a selection area would select the word under it on the Mac) and its
/// focus (the menu's rows don't take it, so the selection shows and ⌘C
/// copies it while it's open; Esc closes it). [onPress] runs at the press
/// and at its release, first, given the place: the editor puts back the
/// selection its own handling of them moved.
class SourceMenu extends StatefulWidget {
  const new({
    required this.entries,
    required this.child,
    super.key,
    this.onPress,
  });

  final List<MenuEntry> Function(Offset at) entries;
  final ValueChanged<Offset>? onPress;
  final Widget child;

  @override
  State<SourceMenu> createState() => _SourceMenuState();
}

class _SourceMenuState extends State<SourceMenu> {
  final _menu = MenuController();
  List<MenuEntry> _entries = const [];
  OpenMenu? _open;

  void _pressed(Offset at) {
    widget.onPress?.call(at);
    setState(() => _entries = widget.entries(at));
  }

  void _released(Offset at) {
    widget.onPress?.call(at);
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !mounted) return;
    _open?.call(box.globalToLocal(at));
  }

  @override
  Widget build(BuildContext context) {
    // The text's selection reaches its child, not the menu's rows, which
    // are built under it but are no part of the text.
    final registrar = SelectionContainer.maybeOf(context);
    Widget selectable(Widget child) => registrar == null
        ? child
        : SelectionRegistrarScope(registrar: registrar, child: child);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, e) => closeOnEscape(_menu, e),
      child: SelectionContainer.disabled(
        child: Menu(
          controller: _menu,
          entries: _entries,
          filter: false,
          keepFocus: true,
          builder: (context, open) {
            _open = open;
            return RawGestureDetector(
              behavior: HitTestBehavior.translucent,
              gestures: {
                _RightClick: GestureRecognizerFactoryWithHandlers<_RightClick>(
                  () => _RightClick(debugOwner: this),
                  (r) => r
                    ..onDown = _pressed
                    ..onUp = _released,
                ),
              },
              child: selectable(widget.child),
            );
          },
        ),
      ),
    );
  }
}

/// A right-click, taken at once: no other gesture under or around it (a
/// selection area's own right-click) sees it.
class _RightClick extends OneSequenceGestureRecognizer {
  new({super.debugOwner});

  ValueChanged<Offset>? onDown;
  ValueChanged<Offset>? onUp;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      event.buttons == kSecondaryButton && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
    onDown?.call(event.position);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent) {
      onUp?.call(event.position);
      stopTrackingPointer(event.pointer);
    } else if (event is PointerCancelEvent) {
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'right-click';
}
