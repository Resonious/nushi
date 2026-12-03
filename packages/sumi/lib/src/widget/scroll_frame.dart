import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:sumi/src/widget/code_text.dart';

/// The two nested scrollables of `CodeText` (B.3.1): a vertical one, and
/// inside it a horizontal one fixed at 0 while wrapping, as re_editor's
/// field nests them; the host's `scrollbarBuilder` wraps each axis that
/// scrolls (the horizontal one only unwrapped). Their offsets go to
/// [builder], which builds the render box. Both clamp at their ends and
/// nothing else moves them when the extent changes: the box keeps its
/// offsets inside `[0, max]` itself, before every layout (B.5.1), so a
/// bounce past an end or a physics' own correction would fight it.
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
    final bars = widget.scrollbarBuilder;
    Widget frame = Scrollable(
      controller: _vertical,
      physics: const _Clamping(),
      viewportBuilder: (context, vertical) {
        Widget inner = Scrollable(
          controller: _horizontal,
          axisDirection: AxisDirection.right,
          physics: widget.wrap
              ? const NeverScrollableScrollPhysics(parent: _Clamping())
              : const _Clamping(),
          viewportBuilder: (context, horizontal) =>
              widget.builder(context, vertical, horizontal),
        );
        if (bars != null && !widget.wrap) {
          inner = bars(context, _horizontal, Axis.horizontal, inner);
        }
        return inner;
      },
    );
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

/// Clamping at both ends, and nothing else: the platform's physics would
/// add `RangeMaintainingScrollPhysics`, which moves the offset itself when
/// the extent shrinks, so the box's own correction would land twice.
class _Clamping extends ClampingScrollPhysics {
  const new();

  @override
  _Clamping applyTo(ScrollPhysics? ancestor) => this;
}
