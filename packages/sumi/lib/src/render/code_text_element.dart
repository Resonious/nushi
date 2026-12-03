import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:sumi/src/render/gutter_layout.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/src/widget/controller.dart';
import 'package:sumi/src/widget/host.dart';
import 'package:sumi/src/widget/theme.dart';

/// The widget of [RenderCodeText]: `CodeText` builds it inside its two
/// scrollables with their offsets. Internal.
class CodeTextBox extends RenderObjectWidget {
  /// A box of [controller] scrolled by [vertical] and [horizontal].
  const new({
    required this.controller,
    required this.theme,
    required this.vertical,
    required this.horizontal,
    required this.caretBlink,
    required this.wrap,
    required this.whitespace,
    required this.indentGuides,
    required this.scrollPastEnd,
    required this.focused,
    required this.padding,
    required this.marks,
    required this.gutters,
    required this.semanticsLabel,
    super.key,
  });

  /// The controller.
  final CodeTextController controller;

  /// The theme.
  final CodeTextTheme theme;

  /// The vertical offset.
  final ViewportOffset vertical;

  /// The horizontal offset.
  final ViewportOffset horizontal;

  /// The caret's blink.
  final ValueListenable<bool> caretBlink;

  /// Whether lines wrap.
  final bool wrap;

  /// Whether whitespace marks show.
  final bool whitespace;

  /// Whether indent guides show.
  final bool indentGuides;

  /// Whether the extent reaches past the last line.
  final bool scrollPastEnd;

  /// Whether the view has focus.
  final bool focused;

  /// The padding.
  final EdgeInsets padding;

  /// The host's range marks.
  final List<MarkSource> marks;

  /// The host's gutter columns.
  final List<GutterColumn> gutters;

  /// The semantics label.
  final String? semanticsLabel;

  @override
  CodeTextElement createElement() => CodeTextElement(this);

  @override
  RenderCodeText createRenderObject(BuildContext context) => RenderCodeText(
    controller: controller,
    theme: theme,
    vertical: vertical,
    horizontal: horizontal,
    textScaler: MediaQuery.textScalerOf(context),
    caretBlink: caretBlink,
    wrap: wrap,
    whitespace: whitespace,
    indentGuides: indentGuides,
    scrollPastEnd: scrollPastEnd,
    focused: focused,
    padding: padding,
    marks: marks,
    gutters: gutters,
    semanticsLabel: semanticsLabel,
  );

  @override
  void updateRenderObject(BuildContext context, RenderCodeText renderObject) {
    renderObject
      ..controller = controller
      ..theme = theme
      ..vertical = vertical
      ..horizontal = horizontal
      ..textScaler = MediaQuery.textScalerOf(context)
      ..caretBlink = caretBlink
      ..wrap = wrap
      ..whitespace = whitespace
      ..indentGuides = indentGuides
      ..scrollPastEnd = scrollPastEnd
      ..focused = focused
      ..padding = padding
      ..marks = marks
      ..gutters = gutters
      ..semanticsLabel = semanticsLabel;
  }
}

/// The element that builds the box's gutter overlays during its layout
/// (B.3.1): each `GutterColumn.cellOverlay` for the rows in view, keyed by
/// column and line, so an overlay keeps its state while its row stays in
/// view.
class CodeTextElement extends RenderObjectElement {
  /// The element of [widget].
  new(CodeTextBox super.widget);

  final Map<Object, Element> _overlays = {};

  @override
  RenderCodeText get renderObject => super.renderObject as RenderCodeText;

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    renderObject.overlayBuilder = _build;
  }

  @override
  void unmount() {
    renderObject.overlayBuilder = null;
    super.unmount();
  }

  void _build(List<GutterOverlay> overlays) {
    owner!.buildScope(this, () {
      final next = <Object, Element>{};
      for (final o in overlays) {
        final widget = o.column.cellOverlay(this, o.row, o.cell);
        final old = _overlays.remove(o.key);
        final built = updateChild(old, widget, o.key);
        if (built != null) next[o.key] = built;
      }
      for (final gone in _overlays.values) {
        updateChild(gone, null, null);
      }
      _overlays
        ..clear()
        ..addAll(next);
    });
  }

  @override
  void visitChildren(ElementVisitor visitor) {
    _overlays.values.forEach(visitor);
  }

  @override
  void forgetChild(Element child) {
    _overlays.removeWhere((_, e) => identical(e, child));
    super.forgetChild(child);
  }

  @override
  void insertRenderObjectChild(RenderBox child, Object slot) =>
      renderObject.insertOverlay(child, slot);

  @override
  void moveRenderObjectChild(RenderBox child, Object oldSlot, Object newSlot) {
    renderObject
      ..removeOverlay(child, oldSlot)
      ..insertOverlay(child, newSlot);
  }

  @override
  void removeRenderObjectChild(RenderBox child, Object slot) =>
      renderObject.removeOverlay(child, slot);
}
