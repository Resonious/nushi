import 'package:flutter/widgets.dart';

import 'package:nushi/theme/theme.dart';

/// `+3 −1`: the lines a change added in green and removed in red, in the
/// code font at [size], a space between. [zeros] false leaves each count
/// out when it's 0; [muted] draws both in the muted ink (a worktree that's
/// gone); [lead] goes before the first one shown.
List<TextSpan> lineCountSpans(
  NushiTheme theme,
  int added,
  int removed, {
  double size = 11,
  bool zeros = true,
  bool muted = false,
  String lead = '',
}) {
  final t = theme.t;
  final parts = [
    if (zeros || added > 0) ('+$added', muted ? t.textMuted : t.done),
    if (zeros || removed > 0) ('−$removed', muted ? t.textMuted : t.crashed),
  ];
  return [
    for (final (i, (text, ink)) in parts.indexed)
      TextSpan(
        text: '${i == 0 ? lead : ' '}$text',
        style: theme.code(ink, size: size),
      ),
  ];
}

/// [lineCountSpans] as a widget, on one line: cut off where there's no
/// room (a narrow Changes bar with Send to agent), never a digit a line.
class LineCounts extends StatelessWidget {
  const new(
    this.added,
    this.removed, {
    super.key,
    this.size = 11,
    this.zeros = true,
    this.lead = '',
  });

  final int added;
  final int removed;
  final double size;
  final bool zeros;
  final String lead;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: lineCountSpans(
        NushiTheme.of(context),
        added,
        removed,
        size: size,
        zeros: zeros,
        lead: lead,
      ),
    ),
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.clip,
  );
}
