import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/composer/selection_float.dart';
import 'package:nushi/editor/source_menu.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:sumi/sumi.dart';

// Reply in a file's source in the Files pane, as in the transcript
// (`TranscriptSelection`): text selected with the pointer shows the
// selection toolbar over it, its action Quote, which opens the reply box
// there.
// What's written goes to the chat's box as a reply card that quotes the
// selection as the right-click's Quote in reply does (its path, its line
// numbers and the text selected, `SourceActions.quoteOf`), with what's
// written as its text. The file stays in sight, to quote more of it.

/// A code view's ([child]'s, over [controller]'s text) Reply: the toolbar
/// over a selection the pointer made, and the reply box it opens; R opens
/// it too in a read-only view (an editable one types it). None while the
/// chat has no box to quote into ([SourceActions.quotes]). A press in the
/// view closes either, as in the transcript, and so does a scroll or a
/// change of the selection the toolbar's; Escape closes the box, and the
/// focus goes back to where it was.
class SourceReply extends StatefulWidget {
  const new({
    required this.controller,
    required this.actions,
    required this.child,
    super.key,
  });

  final CodeTextController controller;

  /// The file, and where a quote goes ([SourceActions.quote]).
  final SourceActions actions;

  final Widget child;

  @override
  State<SourceReply> createState() => _SourceReplyState();
}

class _SourceReplyState extends State<SourceReply> {
  Rect? _at; // the selection's place, in this box, while something floats
  // The box's selection: as it shows in the box, and the card it makes.
  ({String shown, Reply card})? _reply;
  ReplyAnchor _anchor = ReplyAnchor();
  bool _down = false; // a pointer is down on the view
  bool _primary = false; // and it's the main button's press
  bool _selected = false; // the selection changed under that press
  FocusNode? _back; // where the focus was when the box opened

  @override
  void initState() {
    super.initState();
    widget.controller.updates.addListener(_updated);
  }

  @override
  void didUpdateWidget(SourceReply old) {
    super.didUpdateWidget(old);
    if (identical(old.controller, widget.controller)) return;
    old.controller.updates.removeListener(_updated);
    widget.controller.updates.addListener(_updated);
    _at = _reply = null;
  }

  @override
  void dispose() {
    widget.controller.updates.removeListener(_updated);
    super.dispose();
  }

  /// The selection or the text changed: under a press, noted for its
  /// release; else the toolbar goes (keys moved the selection, or typing
  /// replaced it). An open box keeps its quote.
  void _updated() {
    final u = widget.controller.updates.value;
    if (u == null || !u.selectionChanged && !u.docChanged) return;
    if (_down) {
      _selected = true;
    } else if (_reply == null && _at != null) {
      setState(() => _at = null);
    }
  }

  /// The selection's part in view, in this box; null with none in view.
  Rect? _selectionAt() {
    final at = widget.controller.globalRectOfSelection();
    final box = context.findRenderObject() as RenderBox?;
    if (at == null || box == null || !box.hasSize) return null;
    return Rect.fromPoints(
      box.globalToLocal(at.topLeft),
      box.globalToLocal(at.bottomRight),
    );
  }

  void _pointerDown(PointerDownEvent e) {
    _down = true;
    _primary = e.buttons == kPrimaryButton;
    _selected = false;
    if (_at != null) setState(() => _at = _reply = null);
  }

  /// A press let go that selected text: the toolbar shows over it. A
  /// click on the scrollbar or the gutter, or a right-click, offers none;
  /// nor does a chat with no box to quote into ([SourceActions.quotes]).
  void _pointerUp(PointerUpEvent _) {
    final offer = _down && _primary && _selected && widget.actions.quotes;
    _down = false;
    if (!offer || widget.controller.selectedText.trim().isEmpty) return;
    if (_selectionAt() case final at?) setState(() => _at = at);
  }

  /// Opens the reply box on the selection, where it shows (at the top of
  /// the view when it's scrolled out).
  void _open() {
    final c = widget.controller;
    final text = c.selectedText;
    if (text.trim().isEmpty) return;
    final first = c.document.lineAt(c.selection.primary.start) + 1;
    final size = (context.findRenderObject() as RenderBox?)?.size;
    _back = FocusManager.instance.primaryFocus;
    setState(() {
      _at =
          _selectionAt() ??
          _at ??
          Rect.fromLTWH((size?.width ?? 0) / 2, 0, 0, 0);
      _reply = (shown: text, card: widget.actions.quoteOf(text, first));
      _anchor = ReplyAnchor();
    });
  }

  /// The box closed (sent, or Escape): the focus goes back to the view.
  void _close() {
    setState(() => _at = _reply = null);
    final back = _back;
    _back = null;
    if (back != null && back.context != null) back.requestFocus();
  }

  /// Q, no modifier, with text selected in a read-only view and no box
  /// open: opens one, as the toolbar's Quote does.
  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final keys = HardwareKeyboard.instance;
    if (e is KeyUpEvent ||
        e.logicalKey != LogicalKeyboardKey.keyQ ||
        keys.isMetaPressed ||
        keys.isControlPressed ||
        keys.isAltPressed ||
        keys.isShiftPressed ||
        !widget.controller.readOnly ||
        _reply != null ||
        !widget.actions.quotes ||
        widget.controller.selectedText.trim().isEmpty) {
      return KeyEventResult.ignored;
    }
    if (e is KeyDownEvent) _open();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final reply = _reply;
    return Stack(
      children: [
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _key,
          child: NotificationListener<ScrollUpdateNotification>(
            // The toolbar would sit where the selection was.
            onNotification: (_) {
              if (!_down && _reply == null && _at != null) {
                setState(() => _at = null);
              }
              return false;
            },
            child: Listener(
              onPointerDown: _pointerDown,
              onPointerUp: _pointerUp,
              onPointerCancel: (_) => _down = false,
              child: widget.child,
            ),
          ),
        ),
        if (_at case final at?)
          SelectionFloat(
            at: at,
            anchor: reply == null ? null : _anchor,
            child: reply == null
                ? SelectionToolbar(onReply: _open, reply: 'Quote')
                // Its own layer: typing repaints only the box.
                : RepaintBoundary(
                    child: ReplyBox(
                      quote: reply.shown,
                      quoteIsMarkdown: false,
                      onReply: (r) => widget.actions.quote(context, (
                        quote: reply.card.quote,
                        text: r.text,
                        from: '',
                      )),
                      onClose: _close,
                    ),
                  ),
          ),
      ],
    );
  }
}
