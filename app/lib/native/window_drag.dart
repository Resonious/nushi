import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'package:nushi/controls/inline_edit.dart';
import 'package:nushi/native/native.dart';

/// The window and the chrome around it: on the Mac, AppKit's
/// (`window_drag_macos.dart`), whose content runs under the title bar, so
/// a header stands in for it and moves and zooms the window (ADR 0080); on
/// Linux and Windows the system's title bar, above the content (ADR 0104,
/// 0125).
abstract interface class AppWindow {
  /// How far from the window's left edge what's in the main area's top
  /// starts with the sidebar hidden: past the Mac's traffic lights, or a
  /// margin where the title bar isn't over the content.
  double get titleInset;

  /// Whether a header moves the window and zooms it, as the title bar it
  /// stands in for (the Mac's): with the system's title bar, it doesn't.
  bool get headersMoveWindow;

  /// Whether the app's menus go in the system's menu bar (the Mac's):
  /// elsewhere there's none, and Flutter's platform menus would throw.
  bool get menuBar;

  /// Brings the window to the front, as a notification's click does, with
  /// the [token] the desktop gave that click, if any: Wayland's
  /// xdg-activation token or X11's startup id, without which the desktop
  /// may only mark the window as wanting attention.
  Future<void> present({String? token});

  /// A primary press went down on the header at [micros] (the engine's
  /// microseconds, the event's own timestamp): the window may move with
  /// it, once it passes the pan's slop, while its button is held. A call
  /// for a press already let go moves nothing.
  Future<void> arm(int micros);

  /// Zooms the window, as a double click on a title bar does.
  Future<void> zoom();
}

/// Whether the headers move the window ([AppWindow.headersMoveWindow]), as
/// a widget reads it: the phone has no window to move.
bool get headersMoveWindow => !kIsWeb && native.window.headersMoveWindow;

/// A header at the window's top, which has no title bar to hold (the
/// content runs under the traffic lights), doing what a title bar did
/// (ADR 0080): a Stack of [background] (its fill and hairline), the drag
/// area, then [children] (its row, the button that shows the sidebar).
/// A drag anywhere but on a control moves the window, from its title and
/// its marks too; a double click zooms it only in the bar's empty space,
/// not on or beside what's in it. A control (what shows a pointer of its
/// own: the hand, the text's I-beam) keeps its clicks and its drags. Where
/// the headers don't move the window ([headersMoveWindow]: the phone's,
/// Linux's, Windows's), it's only the Stack.
class WindowDrag extends StatefulWidget {
  const new({required this.background, required this.children, super.key});

  /// What's drawn under all of it.
  final Widget background;

  /// What's in the bar.
  final List<Widget> children;

  /// How far beside what's in the bar a click still counts as on it: half
  /// the bar's gap between controls, so a gap in a group of them is theirs.
  static const near = 6.0;

  @override
  State<WindowDrag> createState() => _WindowDragState();
}

class _WindowDragState extends State<WindowDrag> {
  DoubleClick _click = DoubleClick();
  final GlobalKey _content = GlobalKey();

  /// Where each primary press on the drag area went down, until its
  /// release: a click is told by the pointer's own down and up, not by a
  /// tap, which a pan beats once the press moves two points (a click on a
  /// trackpad often does), so such a double click zoomed nothing.
  final Map<int, Offset> _downs = {};

  void _up(PointerUpEvent e) {
    final down = _downs.remove(e.pointer);
    if (down != null && (e.position - down).distance <= kTouchSlop) {
      _clicked(e.position);
    }
  }

  /// A click: on or beside the bar's content it's no click of the bar's,
  /// and the next one starts a double click afresh.
  void _clicked(Offset global) {
    final content = _content.currentContext?.findRenderObject();
    if (content is _RenderContent &&
        content.near(content.globalToLocal(global))) {
      _click = DoubleClick();
    } else if (_click()) {
      native.window.zoom().ignore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final layers = Stack(fit: StackFit.expand, children: widget.children);
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.background,
        if (!headersMoveWindow)
          layers
        else ...[
          Listener(
            onPointerDown: (e) {
              if (e.buttons != kPrimaryButton) return;
              _downs[e.pointer] = e.position;
              // The press may move the window: the Mac moves it from its
              // own events, once the press goes past the pan's slop, while
              // its button is held (HeaderDrag in TitleBar.swift). A drag
              // started from this call, which comes late, could start
              // after the release, and the window followed the pointer.
              // It says when the press went down, in the engine's
              // microseconds of the event's own timestamp: a call for a
              // press already let go moves nothing.
              native.window.arm(e.timeStamp.inMicroseconds).ignore();
            },
            onPointerUp: _up,
            onPointerCancel: (e) => _downs.remove(e.pointer),
            // design: the window drag's arena entry, never a press of its own
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // The window's to move, not a control VoiceOver offers.
              excludeFromSemantics: true,
              // The window's drag in the arena, as a pan: a press that moves
              // is no click of what's in the bar (TitleBand's tap), as the
              // window takes its moves and Flutter sees only the first.
              onPanStart: (_) {},
              // A tap in the arena too, so the pan wins only once the press
              // moves: alone there, it would win every press at once.
              onTap: () {},
            ),
          ),
          _Content(key: _content, child: layers),
        ],
      ],
    );
  }
}

/// The bar's content over its drag area: a press on a control stops there;
/// on anything else what's under it gets the press too (a tooltip, the
/// title's double click), and so does the drag area below.
class _Content extends SingleChildRenderObjectWidget {
  const new({required super.child, super.key});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderContent();
}

class _RenderContent extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final before = result.path.length;
    if (!super.hitTest(result, position: position)) return false;
    return result.path.skip(before).any((e) => _control(e.target));
  }

  /// Whether [position] is on or beside something in the bar: under it, or
  /// within [WindowDrag.near] across, the bar's height through (its row is
  /// centred in it, so a click just above a word is the word's).
  bool near(Offset position) {
    final middle = size.height / 2;
    return [
      position,
      Offset(position.dx, middle),
      Offset(position.dx - WindowDrag.near, middle),
      Offset(position.dx + WindowDrag.near, middle),
    ].any((p) => size.contains(p) && _on(p));
  }

  /// Whether something in the bar is under [p]. A text is only where its
  /// words are: one in an `Expanded` is as wide as the room it was given,
  /// and the rest of that room is the bar's empty space.
  bool _on(Offset p) {
    final result = BoxHitTestResult();
    if (!child!.hitTest(result, position: p)) return false;
    final text = result.path
        .map((e) => e.target)
        .whereType<RenderParagraph>()
        .firstOrNull;
    if (text == null || text.didExceedMaxLines) return true;
    final x = text.globalToLocal(p, ancestor: this).dx;
    final all = TextSelection(
      baseOffset: 0,
      extentOffset: text.text.toPlainText().length,
    );
    return text
        .getBoxesForSelection(all)
        .any((b) => x >= b.left && x <= b.right);
  }

  /// A control shows its own pointer over it; a tooltip's region or a
  /// disabled button's leaves it to what's below.
  static bool _control(HitTestTarget target) =>
      target is RenderMouseRegion &&
      target.cursor != MouseCursor.defer &&
      target.cursor != SystemMouseCursors.basic;
}
