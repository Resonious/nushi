part of 'controls.dart';

/// One of a few, as a filled track with the picked segment raised on it
/// (ADR 0111): the chat header's Chat, Changes and Pull request ([roomy]:
/// [ControlSize.large], a header's), and a value a form saves or sends (a
/// server's scope, a review's verdict), its place's [ControlSize] high.
/// Other views of the same thing are still `PlainTabs` (ADR 0071). The
/// track is a card's fill, so on a card or a dialog ([onCard]) it's a step
/// up from that. A segment takes the keyboard's focus; Enter and Space pick
/// it. Its width doesn't change as it's picked, though its label turns
/// semibold.
class Segmented<T> extends StatelessWidget {
  const new({
    required this.value,
    required this.segments,
    required this.onChanged,
    super.key,
    this.roomy = false,
    this.onCard = false,
    this.tooltip,
    this.badges = const {},
  });

  final T value;
  final List<(T, String)> segments;
  final ValueChanged<T> onChanged;
  final bool roomy;
  final bool onCard;
  final String Function(T)? tooltip; // a segment's, such as its key

  /// A count after a segment's label (Changes' unsent comments), as a
  /// small pill in the accent.
  final Map<T, String> badges;

  /// The track's padding around its segments.
  static const pad = 3.0;

  /// How wide one of [labels], without badges, sets where [context] is, at
  /// [size] (its place's without one): each label as wide as it sets
  /// semibold, as [build] keeps it.
  static double widthOf(
    BuildContext context,
    List<String> labels, {
    ControlSize? size,
    bool roomy = false,
  }) {
    final theme = NushiTheme.of(context);
    final scale = roomy ? ControlSize.large : size ?? ControlSize.of(context);
    final style = theme.ui(
      theme.t.text,
      size: scale.text - 1,
      weight: FontWeight.w600,
    );
    var width = 2 * pad + (roomy ? 2 : 0) * max(0, labels.length - 1);
    for (final l in labels) {
      width += 2 * (roomy ? 14 : 10) + textWidth(context, l, style);
    }
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final scale = roomy ? ControlSize.large : ControlSize.of(context);
    final size = scale.text - 1;
    final corners = BorderRadius.circular(NushiTheme.inner(scale.radius, pad));
    return Container(
      padding: const EdgeInsets.all(pad),
      decoration: BoxDecoration(
        color: onCard ? t.lifted : t.raised,
        borderRadius: BorderRadius.circular(scale.radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: roomy ? 2 : 0,
        children: [
          for (final (v, text) in segments)
            Semantics(
              selected: v == value,
              child: Pressable(
                onTap: () => onChanged(v),
                tooltip: tooltip?.call(v) ?? '',
                builder: (context, look) {
                  final picked = v == value;
                  return Container(
                    // Compact, its label's line and a point either side
                    // (25 in all, as PlainTabs are); else the size's.
                    height: scale == ControlSize.compact
                        ? null
                        : scale.height - 2 * pad,
                    padding: EdgeInsets.symmetric(
                      horizontal: roomy ? 14 : 10,
                      vertical: scale == ControlSize.compact ? 1 : 0,
                    ),
                    decoration: BoxDecoration(
                      color: picked
                          ? t.segment
                          : look.hover
                          ? _tint(t, look)
                          : null,
                      borderRadius: corners,
                      boxShadow: [
                        if (picked)
                          BoxShadow(
                            color: t.shadow,
                            blurRadius: 2,
                            offset: const Offset(0, 1),
                          ),
                      ],
                    ),
                    foregroundDecoration: focusRing(t, look, radius: corners),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        // As wide as the semibold label, picked or not.
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            // Room only: drawn by nothing, read by no one.
                            Visibility.maintain(
                              visible: false,
                              child: ExcludeSemantics(
                                child: RichText(
                                  textScaler: MediaQuery.textScalerOf(context),
                                  // Set as the Text over it is.
                                  text: TextSpan(
                                    text: text,
                                    style: DefaultTextStyle.of(context).style
                                        .merge(
                                          theme.ui(
                                            t.text,
                                            size: size,
                                            weight: FontWeight.w600,
                                          ),
                                        ),
                                  ),
                                ),
                              ),
                            ),
                            Text(
                              text,
                              style: theme.ui(
                                picked ? t.text : t.textSecondary,
                                size: size,
                                weight: picked ? FontWeight.w600 : null,
                              ),
                            ),
                          ],
                        ),
                        if (badges[v] case final count?)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            decoration: BoxDecoration(
                              color: t.accentSoft,
                              borderRadius: BorderRadius.circular(
                                NushiTheme.pill,
                              ),
                            ),
                            child: Text(
                              count,
                              style: theme.ui(t.accentInk, size: 11.5),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
