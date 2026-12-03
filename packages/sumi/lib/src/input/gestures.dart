import 'package:flutter/widgets.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/src/widget/controller.dart';
import 'package:sumi/src/widget/host.dart';

/// The mouse gestures over the text area and the gutter (B.9.5): click,
/// double and triple click, drag with autoscroll, shift-click, a
/// secondary press reported as a `CodeTap`, the text and basic pointers.
/// Mouse kinds only. `CodeText` wraps its scrollables in it.
// Lane (c) fills the body; the constructor is frozen at S2.
class CodeGestures extends StatefulWidget {
  /// Gestures over [child], acting on [controller] through [box].
  const new({
    required this.controller,
    required this.box,
    required this.focusNode,
    required this.onSecondaryTap,
    required this.child,
    super.key,
  });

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

class _CodeGesturesState extends State<CodeGestures> {
  @override
  Widget build(BuildContext context) => widget.child;
}
