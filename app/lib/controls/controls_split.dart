part of 'controls.dart';

/// A button with a second part beside it, a ▾ that opens a menu of how it
/// goes ("Squash and merge" and the other methods): [label] is the way
/// picked, and pressing it does that.
class SplitButton extends StatelessWidget {
  const new({
    required this.label,
    required this.onPressed,
    required this.entries,
    super.key,
    this.kind = ButtonKind.primary,
    this.tooltip = '',
    this.menuTooltip = '',
  });

  final String label;

  /// What pressing [label] does; a Future it returns is waited on, its
  /// part busy meanwhile ([Pressable]).
  final FutureOr<void> Function()? onPressed;
  final List<MenuEntry> entries;
  final ButtonKind kind;
  final String tooltip;
  final String menuTooltip;

  /// One part: rounded on its outer side only.
  Widget _part(
    BuildContext context,
    ControlLook look,
    BorderRadius r,
    Widget child,
  ) {
    final t = NushiTheme.of(context).t;
    final size = ControlSize.of(context);
    return _faded(
      look,
      Container(
        height: size.height,
        padding: EdgeInsets.symmetric(horizontal: size.pad - 2),
        decoration: _buttonBox(t, kind, look, r),
        foregroundDecoration: _ring(t, kind, look, r),
        // As wide as its content, whatever room it's given.
        child: Center(widthFactor: 1, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final fg = _fg(t, kind);
    final size = ControlSize.of(context);
    final round = Radius.circular(size.radius);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Pressable(
            onTap: onPressed,
            tooltip: tooltip,
            ownBusy: true,
            builder: (context, look) => _part(
              context,
              look,
              BorderRadius.horizontal(left: round),
              busyFace(
                look,
                ink: fg,
                size: size.icon,
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.ui(fg, size: size.text, weight: FontWeight.w500),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 1),
        Menu(
          entries: entries,
          builder: (context, open) => Pressable(
            onTap: entries.isEmpty ? null : open,
            tooltip: menuTooltip,
            builder: (context, look) => _part(
              context,
              look,
              BorderRadius.horizontal(right: round),
              Icon(Icons.keyboard_arrow_down, size: 15, color: fg),
            ),
          ),
        ),
      ],
    );
  }
}
