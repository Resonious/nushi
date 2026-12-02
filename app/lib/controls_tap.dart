part of 'controls.dart';

/// A quiet pressable area, a [Pressable] that draws its tint: a light one
/// under the pointer or with the keyboard's focus (unless not [tint]: a
/// card's title, which shows its grip instead) or when [selected], a
/// deeper one from the pointer's going down (a click shows at once, before
/// what it opens is built), no ripple. A button to the keyboard (Tab
/// reaches it, Enter or Space press it) and to a screen reader (or its
/// [role]); without [onTap], none. Under [TouchTargets] at least 44 high.
class Tap extends StatelessWidget {
  const new({
    required this.onTap,
    required this.child,
    super.key,
    this.onSecondaryTapUp,
    this.selected = false,
    this.padding = EdgeInsets.zero,
    this.radius = NushiTheme.control,
    this.tooltip = '',
    this.cursor,
    this.tint = true,
    this.fill,
    this.focusNode,
    this.role = PressRole.button,
    this.guard,
  });

  /// What a press does; a Future it returns is waited on ([Pressable]):
  /// its pressed tint stays meanwhile, with no spinner, as what it opens
  /// shows its effect.
  final FutureOr<void> Function()? onTap;
  final GestureTapUpCallback? onSecondaryTapUp;

  /// [Pressable.guard].
  final Object? guard;

  /// Its focus, for a view that moves the keyboard to it or listens to
  /// its keys (Settings › Keyboard shortcuts' key field); its own without
  /// one.
  final FocusNode? focusNode;
  final Widget child;
  final bool selected;

  /// What it's filled with, selected or not, in the place of the selected
  /// color and of nothing: the pointer's tints go over it (a chat's color).
  final Color? fill;
  final EdgeInsetsGeometry padding;
  final double radius;
  final String tooltip;

  /// The pointer over it, when not the pointing hand (a drag's open hand).
  final MouseCursor? cursor;

  /// Whether the pointer over it tints it.
  final bool tint;

  /// What it is to a screen reader when it has [onTap]: a row that holds
  /// a switch is [PressRole.none], so it stays a switch.
  final PressRole role;

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    final on = onTap != null;
    final rest = fill ?? (selected ? t.selected : null);
    final touch = TouchTargets.of(context);
    return Pressable(
      onTap: onTap,
      onSecondaryTapUp: onSecondaryTapUp,
      focusNode: focusNode,
      tooltip: tooltip,
      cursor: cursor,
      role: on ? role : PressRole.none,
      selected: on && selected ? true : null,
      ownTarget: true,
      guard: guard,
      ownBusy: true,
      builder: (context, look) => Container(
        padding: padding,
        constraints: touch
            ? const BoxConstraints(minHeight: TouchTargets.size)
            : null,
        alignment: touch ? AlignmentDirectional.centerStart : null,
        decoration: BoxDecoration(
          color: look.pressed
              ? (rest == null ? t.pressed : Color.alphaBlend(t.pressed, rest))
              : !selected && tint && (look.hover || look.focus)
              ? (rest == null ? t.hover : Color.alphaBlend(t.hover, rest))
              : rest,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: child,
      ),
    );
  }
}
