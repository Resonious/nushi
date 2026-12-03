import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sumi/src/input/code_text_keys.dart';
import 'package:sumi/src/input/drag_units.dart';
import 'package:sumi/src/input/fold_tooltip.dart';
import 'package:sumi/src/render/fold_geometry.dart';
import 'package:sumi/src/render/hit.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/widget/controller.dart';
import 'package:sumi/src/widget/host.dart';
import 'package:sumi/src/widget/theme.dart';

/// The mouse gestures over the text area and the gutter (B.9.5): click,
/// double and triple click, drag with autoscroll, shift-click, a
/// secondary press reported as a `CodeTap`, the text and basic pointers.
/// Mouse kinds only. `CodeText` wraps its scrollables in it.
class CodeGestures extends StatefulWidget {
  /// Gestures over [child], acting on [controller] through [box].
  const new({
    required this.controller,
    required this.box,
    required this.focusNode,
    required this.onSecondaryTap,
    required this.child,
    this.keys = const CodeTextKeys(),
    this.theme,
    super.key,
  });

  /// The host's bindings: the fold tooltips name their keys through
  /// `tooltipFor`.
  final CodeTextKeys keys;

  /// The theme the fold tooltips are drawn with; null shows none.
  final CodeTextTheme? theme;

  /// The controller.
  final CodeTextController controller;

  /// The render box, when laid out.
  final RenderCodeText? Function() box;

  /// The editor's focus node: a press focuses it.
  final FocusNode focusNode;

  /// The host's secondary-press callback.
  final void Function(CodeTap tap)? onSecondaryTap;

  /// The scrollables and the box.
  final Widget child;

  @override
  State<CodeGestures> createState() => _CodeGesturesState();
}

class _CodeGesturesState extends State<CodeGestures>
    with SingleTickerProviderStateMixin {
  late final Ticker _autoscroll = createTicker(_tick);
  MouseCursor _cursor = SystemMouseCursors.text;
  FoldTip? _tip;

  /// What the press that started this drag selected, and in what unit.
  DragOrigin? _origin;

  /// The pointer during a drag, in global coordinates.
  Offset? _pointer;

  CodeModel get _model => modelOf(widget.controller);

  @override
  void dispose() {
    _autoscroll.dispose();
    super.dispose();
  }

  /// Taps in a series as the platform counts them (B.9.5): macOS holds
  /// at 3, Linux cycles 1-2-3, Windows alternates 2 and 3 after the
  /// second (Flutter's rule).
  static int _count(int raw) => switch (defaultTargetPlatform) {
    TargetPlatform.macOS || TargetPlatform.iOS => raw < 3 ? raw : 3,
    TargetPlatform.windows => raw < 2 ? raw : 2 + raw % 2,
    _ => raw <= 3 ? raw : (raw % 3 == 0 ? 3 : raw % 3),
  };

  static bool get _shift => HardwareKeyboard.instance.isShiftPressed;

  void _select(SelectionRange range) {
    _model.dispatch(
      _model.state.update(
        selection: CodeSelection.single(range),
        event: EditEvent.select,
      ),
    );
  }

  Offset? _local(RenderCodeText box, Offset global) =>
      box.attached ? box.globalToLocal(global) : null;

  void _down(TapDragDownDetails d) {
    if (widget.controller.isComposing) {
      // A press while composing (B.9.5, B-D20): macOS commits the marked
      // text and ends it in the engine, then acts as NSTextView does;
      // Linux and Windows have no reset path, so the press is ignored.
      if (defaultTargetPlatform != TargetPlatform.macOS) {
        _origin = null;
        return;
      }
      widget.controller.commitComposing();
    }
    widget.focusNode.requestFocus();
    final box = widget.box();
    var local = box == null ? null : _local(box, d.globalPosition);
    if (box == null || local == null) return;
    final g = box.geometry;
    // The fold column's strip against the text places the caret, as a
    // press just left of the text does.
    if (g != null &&
        inTextStrip(g.gutter, local.dx) &&
        box.foldChevronAt(local) == null) {
      local = Offset(g.gutter.right, local.dy);
    }
    final count = _count(d.consecutiveTapCount);
    // A chevron toggles its fold, a chip unfolds (B.9.5); neither moves
    // the caret or starts a drag.
    final fold = box.foldChevronAt(local);
    final chip = fold == null ? box.foldChipAt(local) : null;
    if (fold != null || chip != null) {
      _origin = null;
      widget.controller.toggleFold(fold ?? chip!);
      _hoverAt(box, local);
      return;
    }
    final gutter = box.hitGutterAt(local);
    if (gutter != null || local.dx < (box.geometry?.gutter.right ?? 0)) {
      if (gutter == null || gutter.part != GutterPart.number) return;
      _origin = DragOrigin.lines(_model, gutter.line, gutter: true);
      if (_shift) {
        _select(_origin!.extendFrom(_model.selection.primary, _model.doc));
        _origin = DragOrigin.fromSelection(_model, DragUnit.line);
      } else {
        _select(_origin!.selection);
      }
      return;
    }
    final hit = box.hitTextAt(local);
    if (hit == null) return;
    final doc = _model.doc;
    switch (count) {
      case 1 when _shift:
        _shiftClick(hit.offset);
        _origin = DragOrigin.fromSelection(_model, DragUnit.grapheme);
      case 1:
        _model.dispatch(
          _model.state.update(
            selection: CodeSelection.single(
              SelectionRange.caret(hit.offset, bias: hit.bias),
            ),
            event: EditEvent.select,
          ),
        );
        _origin = DragOrigin.caret(hit.offset);
      case 2:
        _origin = DragOrigin.word(_model.state, hit.offset);
        _select(_origin!.selection);
      default:
        _origin = DragOrigin.lines(_model, doc.lineAt(hit.offset));
        _select(_origin!.selection);
    }
  }

  /// Shift-click (B.9.5): Linux and Windows keep the anchor; macOS grows
  /// from the nearer end, from the caret when it is collapsed.
  void _shiftClick(int offset) {
    final r = _model.selection.primary;
    final mac = switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.iOS => true,
      _ => false,
    };
    final anchorCloser = (offset - r.anchor).abs() < (offset - r.head).abs();
    final anchor = mac && anchorCloser ? r.head : r.anchor;
    _select(SelectionRange(anchor, offset));
  }

  void _dragUpdate(Offset global) {
    _pointer = global;
    _extendTo(global);
    final box = widget.box();
    final local = box == null ? null : _local(box, global);
    if (box == null || local == null) return;
    final outside = local.dy < 0 || local.dy > box.size.height;
    if (outside && !_autoscroll.isActive) {
      _autoscroll.start();
    } else if (!outside && _autoscroll.isActive) {
      _autoscroll.stop();
    }
  }

  /// Extends the selection from the drag's origin to the point under
  /// [global], held inside the view's rows.
  void _extendTo(Offset global) {
    final origin = _origin;
    final box = widget.box();
    final local = box == null ? null : _local(box, global);
    if (origin == null || box == null || local == null) return;
    final held = Offset(
      local.dx,
      local.dy.clamp(0, box.size.height - 1).toDouble(),
    );
    if (origin.gutter) {
      final line =
          box.hitGutterAt(Offset(0, held.dy))?.line ??
          _model.doc.lineAt(box.hitTextAt(held)?.offset ?? 0);
      _select(origin.extendTo(_model, line: line));
      return;
    }
    final hit = box.hitTextAt(held);
    if (hit == null) return;
    _select(origin.extendTo(_model, offset: hit.offset));
  }

  /// One autoscroll frame (B.9.5): `ceil(distance / lh)` rows, at most
  /// the rows in view, counted in frames, never time.
  void _tick(Duration _) {
    final box = widget.box();
    final global = _pointer;
    final local = box == null || global == null ? null : _local(box, global);
    final g = box?.geometry;
    final v = box?.vertical;
    if (box == null || local == null || g == null || v is! ScrollPosition) {
      _autoscroll.stop();
      return;
    }
    _extendTo(global!);
    final height = box.size.height;
    final distance = local.dy < 0 ? -local.dy : local.dy - height;
    if (distance <= 0) {
      _autoscroll.stop();
      return;
    }
    final rows = (distance / g.lineHeight).ceil().clamp(1, g.viewportRows);
    final by = rows * g.lineHeight * (local.dy < 0 ? -1 : 1);
    final to = (v.pixels + by).clamp(v.minScrollExtent, v.maxScrollExtent);
    if (to != v.pixels) v.jumpTo(to);
  }

  void _dragEnd() {
    _autoscroll.stop();
    final pointer = _pointer;
    if (pointer != null) _extendTo(pointer);
    _pointer = null;
  }

  void _secondary(TapDownDetails d) {
    widget.focusNode.requestFocus();
    final box = widget.box();
    final local = box == null ? null : _local(box, d.globalPosition);
    if (box == null || local == null) return;
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    final gutter = box.hitGutterAt(local);
    if (gutter != null || local.dx < (box.geometry?.gutter.right ?? 0)) {
      if (gutter == null) return;
      widget.onSecondaryTap?.call(
        CodeTap(
          global: d.globalPosition,
          line: gutter.line,
          column: 0,
          insideSelection: false,
          inGutter: true,
          modifiers: keys,
        ),
      );
      return;
    }
    final hit = box.hitTextAt(local);
    if (hit == null) return;
    final inside = box.selectionContains(local);
    if (!inside) {
      _select(SelectionRange.caret(hit.offset, bias: hit.bias));
    }
    final doc = _model.doc;
    final line = doc.lineAt(hit.offset);
    widget.onSecondaryTap?.call(
      CodeTap(
        global: d.globalPosition,
        line: line,
        column: hit.offset - doc.lineStart(line),
        insideSelection: inside,
        inGutter: false,
        modifiers: keys,
      ),
    );
  }

  void _hover(PointerEvent e) {
    final box = widget.box();
    final local = box == null ? null : _local(box, e.position);
    if (box == null || local == null) return;
    box
      ..hoverPoint = local
      ..onLaidOutUnderPointer = _laidOutUnderPointer;
    _hoverAt(box, local);
  }

  /// A layout moved the rows under the resting pointer: the tooltip and
  /// the cursor follow after the frame (the box already took the hover).
  void _laidOutUnderPointer() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = widget.box();
      final local = box?.hoverPoint;
      if (box == null || local == null || !box.attached) return;
      _hoverAt(box, local);
    });
  }

  /// The pointer at [local]: open chevrons while over the gutter, the
  /// hover tint under a chevron (B.8.2), and the pointer's cursor:
  /// `click` over a chevron or a chip, `basic` elsewhere in the gutter,
  /// `text` over the text (B.9.5).
  void _hoverAt(RenderCodeText box, Offset local) {
    final hover = box.foldHoverAt(local);
    box.foldHover = hover;
    final gutter = box.geometry?.gutter;
    final right = gutter?.right ?? 0;
    final MouseCursor cursor;
    if (hover.chevron != null) {
      cursor = SystemMouseCursors.click;
    } else if (local.dx < right &&
        !(gutter != null && inTextStrip(gutter, local.dx))) {
      cursor = SystemMouseCursors.basic;
    } else if (box.foldChipAt(local) != null) {
      cursor = SystemMouseCursors.click;
    } else {
      cursor = SystemMouseCursors.text;
    }
    final me = context.findRenderObject();
    final tip = me is RenderBox
        ? foldTipAt(box, me, widget.keys, local, hover.chevron)
        : null;
    if (cursor != _cursor || tip != _tip) {
      setState(() {
        _cursor = cursor;
        _tip = tip;
      });
    }
  }

  void _exit(PointerExitEvent e) {
    final box = widget.box();
    box?.hoverPoint = null;
    if (box != null && box.attached) box.foldHover = FoldHover.none;
    if (_tip != null) setState(() => _tip = null);
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: _cursor,
    onEnter: _hover,
    onHover: _hover,
    onExit: _exit,
    child: RawGestureDetector(
      gestures: {
        TapAndPanGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<TapAndPanGestureRecognizer>(
              () => TapAndPanGestureRecognizer(
                supportedDevices: const {PointerDeviceKind.mouse},
              ),
              (r) => r
                ..dragStartBehavior = DragStartBehavior.down
                ..onTapDown = _down
                ..onDragStart = ((d) => _dragUpdate(d.globalPosition))
                ..onDragUpdate = ((d) => _dragUpdate(d.globalPosition))
                ..onDragEnd = ((_) => _dragEnd())
                ..onCancel = _dragEnd,
            ),
        TapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              () => TapGestureRecognizer(
                supportedDevices: const {PointerDeviceKind.mouse},
              ),
              (r) => r.onSecondaryTapDown = _secondary,
            ),
      },
      child: switch (widget.theme) {
        null => widget.child,
        final theme => FoldTooltip(
          tip: _tip,
          theme: theme,
          child: widget.child,
        ),
      },
    ),
  );
}
