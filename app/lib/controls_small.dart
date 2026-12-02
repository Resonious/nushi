part of 'controls.dart';

/// A link inside text or beside it, to go somewhere ("Settings ›
/// Agents"): the link color, underlined under the pointer or when focused.
/// [roomFor]: labels it keeps room for, as a [Button]'s. Busy, its text's
/// room is kept, unseen, and the spinner is at its start (ADR 0153).
class LinkText extends StatelessWidget {
  const new(
    this.text, {
    required this.onTap,
    super.key,
    this.size = 13,
    this.mono = false,
    this.tooltip = '',
    this.roomFor = const [],
    this.guard,
  });

  final String text;

  /// What a press does; a Future it returns is waited on ([Pressable]).
  final FutureOr<void> Function()? onTap;

  /// [Pressable.guard].
  final Object? guard;
  final double size;
  final bool mono;
  final String tooltip;

  /// Labels it keeps room for, the widest of them and [text] setting its
  /// width, its text at the start: one whose text changes as it's pressed
  /// (Show, then Hide) doesn't change width, so nothing beside it moves.
  final List<String> roomFor;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    return Pressable(
      onTap: onTap,
      tooltip: tooltip,
      role: PressRole.link,
      guard: guard,
      ownBusy: true,
      builder: (context, look) {
        final color = look.enabled ? t.link : t.textMuted;
        final style = mono
            ? theme.code(color, size: size)
            : theme.ui(color, size: size);
        final shown = Text(
          text,
          style: style.copyWith(
            decoration: look.hover || look.focus
                ? TextDecoration.underline
                : null,
            decorationColor: color,
          ),
        );
        // The texts it keeps room for are laid out with its own and
        // never shown, as a Button's.
        final room = [
          for (final l in roomFor)
            if (l != text) l,
        ];
        final face = room.isEmpty
            ? shown
            : IndexedStack(
                alignment: AlignmentDirectional.centerStart,
                children: [
                  shown,
                  for (final l in room) Text(l, style: style),
                ],
              );
        return busyFace(
          look,
          ink: color,
          size: size,
          at: AlignmentDirectional.centerStart,
          face,
        );
      },
    );
  }
}

/// A small icon button: a tint under the pointer and its [tooltip]. Only
/// where the icon alone says what it does. [held] keeps the tint while what
/// it toggles is on (a pinned message's pin); [lit] fills it with the
/// accent's soft tint and draws it in the accent, a toggle that's on and
/// must read so at a glance (the preview's source button). [danger] fills
/// it solid red,
/// the icon in the window's background, where stopping must stand out (a
/// running server's Stop). Busy, the spinner takes the icon's place in its
/// ink (ADR 0153); [IconTap.working] draws its own.
class IconTap extends StatelessWidget {
  const new(
    IconData this.icon, {
    required this.tooltip,
    required this.onTap,
    super.key,
    this.guard,
    this.size = 16,
    this.color,
    this.padding = 5,
    this.held = false,
    this.danger = false,
    this.lit = false,
  }) : line = null,
       glyph = null,
       _working = false;

  /// The same button with a drawn [LineIcon].
  const new line(
    LineIcon this.line, {
    required this.tooltip,
    required this.onTap,
    super.key,
    this.guard,
    this.size = 16,
    this.color,
    this.padding = 5,
    this.held = false,
    this.danger = false,
    this.lit = false,
  }) : icon = null,
       glyph = null,
       _working = false;

  /// The same button with [glyph] drawn in the icon's place, at the
  /// icon's size and in its color (a chevron that turns).
  const new drawn(
    Widget Function(double size, Color color) this.glyph, {
    required this.tooltip,
    required this.onTap,
    super.key,
    this.guard,
    this.size = 16,
    this.color,
    this.padding = 5,
  }) : icon = null,
       line = null,
       _working = false,
       held = false,
       danger = false,
       lit = false;

  /// A button for something that runs: held down (tinted) with [glyph]
  /// (a spinner) at rest, and [icon] (✕, to stop it) under the pointer.
  const new working(
    Widget Function(double size, Color color) this.glyph,
    IconData this.icon, {
    required this.tooltip,
    required this.onTap,
    super.key,
    this.guard,
    this.size = 16,
    this.color,
    this.padding = 5,
  }) : line = null,
       _working = true,
       held = false,
       danger = false,
       lit = false;

  final IconData? icon;
  final LineIcon? line;
  final Widget Function(double size, Color color)? glyph;
  final bool _working;
  final bool held;
  final bool danger;
  final bool lit;
  final String tooltip;

  /// What a press does; a Future it returns is waited on ([Pressable]).
  final FutureOr<void> Function()? onTap;

  /// [Pressable.guard].
  final Object? guard;
  final double size;
  final Color? color;

  /// The room around the icon, on each side (5; 3 in a menu's row;
  /// [header] in the chat's header).
  final double padding;

  /// The [padding] of the chat header's icon buttons, 32 points square
  /// (ADR 0111): the terminal's, the Files pane's, the browser's, the
  /// details' and the chat's menu.
  static const header = 8.0;

  /// How far a bar's button's fill (lit, under the pointer, its menu open)
  /// sits inside its box, 28 points or more (the chat header's, a pane's
  /// top rows, Files' and the browser's bars), so two side by side keep a
  /// gap (4) between their fills, as Claude desktop's do; the whole box
  /// still takes the click. A smaller one (in a card, a row) has none, nor
  /// a [danger] one, which is a solid button.
  static const fillInset = 2.0;

  /// The least box that takes [fillInset].
  static const _insetBox = 28.0;

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    return Pressable(
      onTap: onTap,
      guard: guard,
      tooltip: tooltip,
      // A working one's spinner is its own already.
      ownBusy: true,
      builder: (context, look) {
        // Off reads as off (Claude desktop's Back with nowhere to go);
        // under the pointer one that isn't comes up to the text's color.
        // A filled one (danger, lit) keeps its ink and fades as a filled
        // button does, so a red Stop that can't be pressed keeps its mark.
        final filled = danger || lit;
        final tint = !look.enabled && !filled
            ? t.textMuted.withValues(alpha: 0.4)
            : danger
            ? t.base
            : lit
            ? t.accentInk
            : look.hover && color == null
            ? t.text
            : color ?? t.textSecondary;
        // A red Stop is a solid button, not a lit one: it keeps its size.
        final inset = !danger && size + padding * 2 >= _insetBox
            ? fillInset
            : 0.0;
        final mark =
            (_working && look.hover ? null : glyph?.call(size, tint)) ??
            line?.view(size: size, color: tint) ??
            Icon(icon, size: size, color: tint);
        final Widget button = Container(
          margin: EdgeInsets.all(inset),
          padding: EdgeInsets.all(padding - inset),
          decoration: BoxDecoration(
            color: danger
                ? _over(t, look, t.crashed)
                : lit
                ? _over(t, look, t.accentSoft)
                : look.hover
                ? _tint(t, look)
                : _working || held
                ? t.hover
                : null,
            borderRadius: BorderRadius.circular(NushiTheme.control),
          ),
          foregroundDecoration: focusRing(t, look),
          child: _working ? mark : busyFace(look, ink: tint, size: size, mark),
        );
        return filled ? _faded(look, button) : button;
      },
    );
  }
}

/// A round color to pick: [color], or with none a hollow ring, the one
/// picked ([selected]) ringed. [tooltip] names it; the ring and the name are
/// there without a pointer, and Tab, Enter and Space work it like any
/// control.
class Swatch extends StatelessWidget {
  const new({
    required this.color,
    required this.tooltip,
    required this.onTap,
    super.key,
    this.selected = false,
  });

  /// How much room it takes, and the color's own size in it.
  static const size = 18.0;
  static const _dot = 12.0;

  final Color? color;
  final String tooltip;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: onTap,
        tooltip: tooltip,
        builder: (context, look) => _faded(
          look,
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: look.focus
                  ? Border.all(color: t.focus, width: 2)
                  : selected
                  ? Border.all(color: t.text, width: 1.5)
                  : look.hover
                  ? Border.all(color: t.fieldBorderHover, width: 1.5)
                  : null,
            ),
            child: Container(
              width: _dot,
              height: _dot,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                border: color == null
                    ? Border.all(color: t.textSecondary, width: 1.5)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Six dots in two columns of three: what can be dragged by here.
class DragGrip extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(8, 12),
    painter: _Dots(NushiTheme.of(context).t.grip),
  );
}

class _Dots extends CustomPainter {
  new(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (final x in [2.0, 6.0]) {
      for (final y in [2.0, 6.0, 10.0]) {
        canvas.drawCircle(Offset(x, y), 1.1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dots old) => old.color != color;
}

/// A small pill that goes somewhere (a chat's Jira issue): the accent's
/// ink on its soft fill, in code type when [mono], a tint under the
/// pointer and the ring when focused.
class PillLink extends StatelessWidget {
  const new(
    this.text, {
    required this.onTap,
    super.key,
    this.mono = false,
    this.tooltip = '',
  });

  final String text;
  final VoidCallback? onTap;
  final bool mono;
  final String tooltip;

  /// What it adds to its text's width: its padding.
  static const room = 18.0;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    return Pressable(
      onTap: onTap,
      tooltip: tooltip,
      builder: (context, look) => _faded(
        look,
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: room / 2,
            vertical: 2,
          ),
          decoration: BoxDecoration(
            color: _over(t, look, t.accentSoft),
            borderRadius: BorderRadius.circular(NushiTheme.pill),
          ),
          foregroundDecoration: focusRing(
            t,
            look,
            radius: BorderRadius.circular(NushiTheme.pill),
          ),
          child: Text(
            text,
            style: mono
                ? theme.code(t.accentInk, size: 11.5)
                : theme.ui(t.accentInk, size: 12, weight: FontWeight.w500),
          ),
        ),
      ),
    );
  }
}
