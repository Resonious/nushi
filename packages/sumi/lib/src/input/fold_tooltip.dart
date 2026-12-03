import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sumi/src/input/code_text_keys.dart';
import 'package:sumi/src/render/fold_geometry.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/src/widget/controller.dart';
import 'package:sumi/src/widget/theme.dart';

/// What the fold column's tooltip says and the rect (in the tooltip
/// widget's coordinates) it points at (B.8.2).
typedef FoldTip = ({String words, Rect around});

/// The fold view's tooltips (B.8.2): "Fold" or "Unfold" with the key over
/// a chevron, "N lines" over a chip. The gestures say what the pointer
/// is over; the tip shows after a short rest, as a platform tooltip does,
/// and goes when the pointer leaves. With no `Overlay` above (a bare
/// view) it shows nothing. The chevrons and the chip stay painted: the
/// tip takes no pointer and no focus, and has no button semantics.
class FoldTooltip extends StatefulWidget {
  /// A tooltip over [child] for [tip], drawn with [theme]'s colours.
  const new({
    required this.tip,
    required this.theme,
    required this.child,
    super.key,
  });

  /// What the pointer rests on, or null.
  final FoldTip? tip;

  /// Its colours: `foldChipText` filled, `background` words.
  final CodeTextTheme theme;

  /// The view.
  final Widget child;

  /// How long the pointer rests before the tip shows.
  static const Duration wait = Duration(milliseconds: 500);

  @override
  State<FoldTooltip> createState() => _FoldTooltipState();
}

class _FoldTooltipState extends State<FoldTooltip> {
  final GlobalKey<RawTooltipState> _tooltip = GlobalKey();
  Timer? _timer;
  FoldTip? _shown;

  @override
  void didUpdateWidget(FoldTooltip old) {
    super.didUpdateWidget(old);
    if (widget.tip == old.tip) return;
    _timer?.cancel();
    _timer = null;
    _shown = null;
    final tip = widget.tip;
    if (tip == null || Overlay.maybeOf(context) == null) return;
    _timer = Timer(FoldTooltip.wait, () {
      if (!mounted) return;
      setState(() => _shown = tip);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _tooltip.currentState?.ensureTooltipVisible(),
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (Overlay.maybeOf(context) == null) return widget.child;
    final shown = _shown;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (shown != null)
          Positioned.fromRect(
            rect: shown.around,
            child: IgnorePointer(
              child: RawTooltip(
                key: _tooltip,
                semanticsTooltip: null,
                triggerMode: TooltipTriggerMode.manual,
                enableFeedback: false,
                // The bubble takes no pointer, so it never covers the
                // pointer's target and makes the view see an exit.
                ignorePointer: true,
                positionDelegate: _clearOfRow,
                tooltipBuilder: (context, animation) => FadeTransition(
                  opacity: animation,
                  child: _Words(shown.words, widget.theme),
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
      ],
    );
  }
}

/// Space between a fold tooltip and the row it points at, and the least
/// space it keeps from the overlay's edges.
const double _tipGap = 4;

/// Where a fold tooltip goes (B.8.2): centred on its target, wholly below
/// the target's row, or above it when there is no room below, so it never
/// covers the chevron or the chip it names.
Offset _clearOfRow(TooltipPositionContext c) {
  final tip = c.tooltipSize;
  final room = c.overlaySize;
  final bottom = c.target.dy + c.targetSize.height / 2;
  final top = c.target.dy - c.targetSize.height / 2;
  final below = bottom + _tipGap;
  final y = below + tip.height <= room.height - _tipGap || top < tip.height
      ? below
      : top - _tipGap - tip.height;
  final maxX = room.width - _tipGap - tip.width;
  final x = c.target.dx - tip.width / 2;
  return Offset(maxX < _tipGap ? x : x.clamp(_tipGap, maxX), y);
}

class _Words extends StatelessWidget {
  const new(this.words, this.theme);

  final String words;
  final CodeTextTheme theme;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: theme.foldChipText,
      borderRadius: BorderRadius.circular(theme.foldChipRadius),
    ),
    child: Text(
      words,
      style: theme.lineNumber.copyWith(color: theme.background),
    ),
  );
}

/// The fold tooltip for the pointer at [local] in [box] (B.8.2), its rect
/// in [me]'s coordinates: over [chevron] "Fold" or "Unfold" with the
/// key ([keys]' `tooltipFor`), over a chip its hidden lines.
FoldTip? foldTipAt(
  RenderCodeText box,
  RenderBox me,
  CodeTextKeys keys,
  Offset local,
  int? chevron,
) {
  final g = box.geometry;
  final metrics = box.metrics;
  if (g == null || metrics == null || !me.attached) {
    return null;
  }
  final model = modelOf(box.controller);
  final folds = model.folds;
  final String words;
  Rect? around;
  if (chevron != null) {
    final folded = folds.at(chevron) != null;
    final key = folded ? CodeKey.unfold : CodeKey.fold;
    final plain = folded ? 'Unfold' : 'Fold';
    words = keys.tooltipFor?.call(key, plain) ?? plain;
    for (final p in box.rowsInView.pieces) {
      if (p.line != chevron) continue;
      around = chevronBox(g.gutter, p.top, g.lineHeight);
      break;
    }
  } else {
    final line = box.foldChipAt(local);
    final block = line == null ? null : folds.at(line);
    if (line == null || block == null) return null;
    final n = block.lastHidden - block.header;
    words = n == 1 ? '1 line' : '$n lines';
    for (final p in box.rowsInView.pieces) {
      if (p.line != line) continue;
      around = chipBoxOf(p, model, g, metrics, wrap: box.wrap) ?? around;
    }
  }
  if (around == null) return null;
  Offset to(Offset o) => me.globalToLocal(box.localToGlobal(o));
  return (
    words: words,
    around: Rect.fromPoints(to(around.topLeft), to(around.bottomRight)),
  );
}
