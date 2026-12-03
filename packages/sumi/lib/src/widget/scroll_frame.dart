import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:sumi/src/widget/code_text.dart';

/// The two nested scrollables of `CodeText` (B.3.1): a vertical one, and
/// inside it a horizontal one fixed at 0 while wrapping, as re_editor's
/// field nests them; the host's `scrollbarBuilder` wraps each axis. Their
/// offsets go to [builder], which builds the render box.
// Lane (b) fills the body; the constructor is frozen at S2. The stub
// nests the scrollables with no scrollbar of the platform's.
class CodeScrollFrame extends StatefulWidget {
  /// A frame of [builder] scrolled by [vertical] and [horizontal] (each
  /// owned here when null).
  const new({
    required this.wrap,
    required this.builder,
    this.vertical,
    this.horizontal,
    this.scrollbarBuilder,
    super.key,
  });

  /// Whether lines wrap (the horizontal offset stays at 0).
  final bool wrap;

  /// The host's vertical controller.
  final ScrollController? vertical;

  /// The host's horizontal controller.
  final ScrollController? horizontal;

  /// The host's scrollbar.
  final CodeScrollbarBuilder? scrollbarBuilder;

  /// Builds the box with both offsets.
  final Widget Function(
    BuildContext context,
    ViewportOffset vertical,
    ViewportOffset horizontal,
  )
  builder;

  @override
  State<CodeScrollFrame> createState() => _CodeScrollFrameState();
}

class _CodeScrollFrameState extends State<CodeScrollFrame> {
  ScrollController? _ownVertical;
  ScrollController? _ownHorizontal;

  ScrollController get _vertical =>
      widget.vertical ?? (_ownVertical ??= ScrollController());

  ScrollController get _horizontal =>
      widget.horizontal ?? (_ownHorizontal ??= ScrollController());

  @override
  void dispose() {
    _ownVertical?.dispose();
    _ownHorizontal?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget frame = Scrollable(
      controller: _vertical,
      viewportBuilder: (context, vertical) => Scrollable(
        controller: _horizontal,
        axisDirection: AxisDirection.right,
        physics: widget.wrap ? const NeverScrollableScrollPhysics() : null,
        viewportBuilder: (context, horizontal) =>
            widget.builder(context, vertical, horizontal),
      ),
    );
    final bars = widget.scrollbarBuilder;
    if (bars != null) {
      frame = bars(context, _vertical, Axis.vertical, frame);
    }
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context)
          .copyWith(scrollbars: false, overscroll: false),
      child: frame,
    );
  }
}
