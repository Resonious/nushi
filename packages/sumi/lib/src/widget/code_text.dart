import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:sumi/src/input/code_text_keys.dart';
import 'package:sumi/src/input/gestures.dart';
import 'package:sumi/src/input/input_client.dart';
import 'package:sumi/src/input/key_router.dart';
import 'package:sumi/src/input/read_only_keys.dart';
import 'package:sumi/src/render/code_text_element.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/src/widget/caret_blink.dart';
import 'package:sumi/src/widget/controller.dart';
import 'package:sumi/src/widget/host.dart';
import 'package:sumi/src/widget/scroll_frame.dart';
import 'package:sumi/src/widget/theme.dart';

/// Builds a scrollbar for one [axis] of a `CodeText` around [child],
/// driven by [controller] (the app passes its `MacScrollbar`).
typedef CodeScrollbarBuilder = Widget Function(
  BuildContext context,
  ScrollController controller,
  Axis axis,
  Widget child,
);

/// Reads and edits code (B.12.1): one widget for both, read-only being
/// the controller's. It lays out only the rows in view, in one render box
/// with the host's gutter columns and range marks. On the web it is
/// read-only whatever the controller says, and asserts in debug that the
/// controller is (decision 4).
///
/// A rebuild with `marks` and `gutters` lists holding the same objects
/// subscribes and lays out nothing; a new [keys] object never lays out or
/// paints; a new [theme] that compares equal keeps every cache.
class CodeText extends StatefulWidget {
  /// A view of [controller]'s text drawn with [theme].
  const new({
    required this.controller,
    required this.theme,
    super.key,
    this.focusNode,
    this.wrap = true,
    this.whitespace = false,
    this.indentGuides = false,
    this.scrollPastEnd = false,
    this.padding = EdgeInsets.zero,
    this.marks = const <MarkSource>[],
    this.gutters = const <GutterColumn>[],
    this.keys = const CodeTextKeys(),
    this.onSecondaryTap,
    this.onGoToLine,
    this.onEscape,
    this.scrollbarBuilder,
    this.verticalScroll,
    this.horizontalScroll,
    this.semanticsLabel,
  });

  /// The text, its selection, history, folds and place.
  final CodeTextController controller;

  /// Everything drawn that is not the text.
  final CodeTextTheme theme;

  /// The editor's focus node; one is made when null.
  final FocusNode? focusNode;

  /// Whether long lines wrap at the text area's width.
  final bool wrap;

  /// Whether whitespace marks show (special marks always do).
  final bool whitespace;

  /// Whether indent guides show.
  final bool indentGuides;

  /// Whether the view scrolls until the last line is at the top.
  final bool scrollPastEnd;

  /// Space around the gutter and the text; a change of `top` keeps the
  /// anchored line still (B.5.3).
  final EdgeInsets padding;

  /// The host's range marks (find hits).
  final List<MarkSource> marks;

  /// The host's gutter columns (change marks, Blame).
  final List<GutterColumn> gutters;

  /// The editor's bindings and the host's own keys.
  final CodeTextKeys keys;

  /// A secondary press: the host opens its menu.
  final void Function(CodeTap tap)? onSecondaryTap;

  /// The go-to-line key's prompt; null leaves the key unbound.
  final VoidCallback? onGoToLine;

  /// Escape on macOS when not composing; null invokes `DismissIntent`.
  final VoidCallback? onEscape;

  /// The host's scrollbar.
  final CodeScrollbarBuilder? scrollbarBuilder;

  /// The vertical scroll controller; one is made when null.
  final ScrollController? verticalScroll;

  /// The horizontal scroll controller; one is made when null.
  final ScrollController? horizontalScroll;

  /// The text field's accessibility label (the app passes the path).
  final String? semanticsLabel;

  /// True inside a read-only `CodeText`, false inside an editable one,
  /// null outside any (the app's save-on-blur, type-to-write and key
  /// checks). It registers no dependency, so it suits an event handler; a
  /// build that shows the mode reads [maybeOf].
  static bool? readOnlyAt(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_ScopeHolder>()?.scope.readOnly;

  /// The `CodeText` around [context], if any; [context] depends on it, so
  /// a widget that builds from it builds again when it changes.
  static CodeTextScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ScopeHolder>()?.scope;

  /// Holds the caret still and starts no blink timer (tests); reset by
  /// `CodeTextStats.reset()`.
  @visibleForTesting
  static bool debugDeterministicCaret = false;

  @override
  State<CodeText> createState() => _CodeTextState();
}

/// What an ancestor's context sees of the `CodeText` around it.
@immutable
final class CodeTextScope {
  /// The scope of a view of [controller].
  const new({
    required this.controller,
    required this.readOnly,
    required this.isComposing,
  });

  /// The view's controller.
  final CodeTextController controller;

  /// Whether the view is read-only.
  final bool readOnly;

  /// Whether an input method is composing in it.
  final bool isComposing;

  @override
  bool operator ==(Object other) =>
      other is CodeTextScope &&
      identical(other.controller, controller) &&
      other.readOnly == readOnly &&
      other.isComposing == isComposing;

  @override
  int get hashCode => Object.hash(controller, readOnly, isComposing);
}

class _ScopeHolder extends InheritedWidget {
  const new({required this.scope, required super.child});

  final CodeTextScope scope;

  @override
  bool updateShouldNotify(_ScopeHolder oldWidget) => oldWidget.scope != scope;
}

class _CodeTextState extends State<CodeText> {
  final GlobalKey _boxKey = GlobalKey();
  late final CaretBlink _blink = CaretBlink(half: widget.theme.caretBlink);
  FocusNode? _ownFocus;
  bool _focused = false;
  late CodeTextScope _scope = _scopeNow();
  late CodeInputClient _input = _newInput();

  /// The input client of the widget's controller.
  CodeInputClient _newInput() => CodeInputClient(
    controller: widget.controller,
    box: _box,
    onSelector: (name) => performCodeSelector(_keyInputs(context), name),
  );

  FocusNode get _focus =>
      widget.focusNode ?? (_ownFocus ??= FocusNode(debugLabel: 'CodeText'));

  RenderCodeText? _box() =>
      _boxKey.currentContext?.findRenderObject() as RenderCodeText?;

  CodeTextScope _scopeNow() {
    final c = widget.controller;
    assert(!kIsWeb || c.readOnly, 'CodeText is read-only on the web');
    return CodeTextScope(
      controller: c,
      readOnly: readOnlyIn(c),
      isComposing: c.isComposing,
    );
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
    widget.controller.addListener(_controllerChanged);
    attachInput(widget.controller, _input);
    _focused = _focus.hasFocus;
    // Mounted on a node that has focus already: the caret blinks and the
    // connection opens as on a focus change, once the view is in the tree
    // (the connection reads its View).
    if (_focused) {
      _blink.restart();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _updateInput();
      }, debugLabel: 'CodeText.focusedAtMount');
    }
  }

  @override
  void didUpdateWidget(CodeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownFocus)?.removeListener(_focusChanged);
      if (widget.focusNode != null) {
        _ownFocus?.dispose();
        _ownFocus = null;
      }
      _focus.addListener(_focusChanged);
      _focused = _focus.hasFocus;
      _focused ? _blink.restart() : _blink.stop();
    }
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_controllerChanged);
      widget.controller.addListener(_controllerChanged);
      // The input client is the controller's: the old one closes and the
      // new controller's opens below as focus and mode allow.
      attachInput(oldWidget.controller, null);
      _input.dispose();
      _input = _newInput();
      attachInput(widget.controller, _input);
      _scope = _scopeNow();
    }
    _blink.half = widget.theme.caretBlink;
    _updateInput();
  }

  @override
  void dispose() {
    _focus.removeListener(_focusChanged);
    widget.controller.removeListener(_controllerChanged);
    attachInput(widget.controller, null);
    _input.dispose();
    _ownFocus?.dispose();
    _blink
      ..stop()
      ..dispose();
    super.dispose();
  }

  void _focusChanged() {
    final focused = _focus.hasFocus;
    if (focused == _focused) return;
    focused ? _blink.restart() : _blink.stop();
    setState(() => _focused = focused);
    _updateInput();
  }

  void _controllerChanged() {
    // A caret move or an edit shows the caret and restarts its blink.
    if (_focused) _blink.restart();
    final scope = _scopeNow();
    if (scope == _scope) return;
    setState(() => _scope = scope);
    _updateInput();
  }

  /// The input connection follows focus and mode (B.9.1).
  void _updateInput() =>
      _input.update(context, focused: _focused, readOnly: _scope.readOnly);

  KeyInputs _keyInputs(BuildContext context) => KeyInputs(
    context: context,
    controller: widget.controller,
    box: _box,
    keys: widget.keys,
    readOnly: _scope.readOnly,
    onGoToLine: widget.onGoToLine,
    onEscape: widget.onEscape,
  );

  @override
  Widget build(BuildContext context) {
    final w = widget;
    return _ScopeHolder(
      scope: _scope,
      child: Focus(
        focusNode: _focus,
        onKeyEvent: (node, event) =>
            handleCodeKey(_keyInputs(node.context ?? context), event),
        child: CodeGestures(
          controller: w.controller,
          box: _box,
          focusNode: _focus,
          onSecondaryTap: w.onSecondaryTap,
          keys: w.keys,
          theme: w.theme,
          child: CodeScrollFrame(
            wrap: w.wrap,
            vertical: w.verticalScroll,
            horizontal: w.horizontalScroll,
            scrollbarBuilder: w.scrollbarBuilder,
            builder: (context, vertical, horizontal) => CodeTextBox(
              key: _boxKey,
              controller: w.controller,
              theme: w.theme,
              vertical: vertical,
              horizontal: horizontal,
              caretBlink: _blink,
              wrap: w.wrap,
              whitespace: w.whitespace,
              indentGuides: w.indentGuides,
              scrollPastEnd: w.scrollPastEnd,
              focused: _focused,
              padding: w.padding,
              marks: w.marks,
              gutters: w.gutters,
              semanticsLabel: w.semanticsLabel,
            ),
          ),
        ),
      ),
    );
  }
}
