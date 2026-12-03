import 'dart:math' as math;
import 'dart:ui';

import 'package:meta/meta.dart';
import 'package:sumi/src/fold/fold_state.dart';
import 'package:sumi/src/layout/code_metrics.dart';
import 'package:sumi/src/layout/line_measurer.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/widget/host.dart';

// What the fold view draws and where (B.8.2), read by the chevron, hover
// and chip painters, the fold hit tests and the row walk alike, so a
// press lands exactly on what was drawn.

/// What a line's chevron shows in the fold column (B.8.2).
enum Chevron {
  /// No chevron: the line heads no range, or it can fold and the pointer
  /// is not over the gutter.
  none,

  /// `⌄` in `theme.foldChevron`: the line heads a range that can fold,
  /// shown only while the pointer is over the gutter.
  open,

  /// `›` in `theme.foldChevronFolded`: the line heads a folded block,
  /// always shown.
  folded,
}

/// Where the pointer is, as far as the fold view's look goes: whether it
/// is over the gutter (open chevrons show) and the header whose chevron
/// it is over (that range takes the hover tint), or null. The render box
/// keeps one; a change re-records the content and lays out nothing.
@immutable
final class FoldHover {
  /// The pointer over the gutter when [overGutter], over [chevron]'s
  /// chevron when that is not null.
  const new({this.overGutter = false, this.chevron});

  /// The pointer away from the gutter.
  static const FoldHover none = FoldHover();

  /// Whether the pointer is anywhere over the gutter.
  final bool overGutter;

  /// The header line whose chevron is under the pointer, or null.
  final int? chevron;

  @override
  bool operator ==(Object other) =>
      other is FoldHover &&
      other.overGutter == overGutter &&
      other.chevron == chevron;

  @override
  int get hashCode => Object.hash(overGutter, chevron);
}

/// The gap between a header's last glyph and its chip.
const double chipGap = 4;

/// The chip's padding on each side of its `…`.
const double chipPadding = 6;

/// What [line]'s chevron shows under [hover]: [Chevron.folded] when
/// `model.folds.at(line)` is a folded block (whatever the pointer does),
/// [Chevron.open] when `model.foldRanges.startingAt(line)` is a range and
/// the pointer is over the gutter, else [Chevron.none]. O(log F + log Rf),
/// never a walk over the file.
Chevron chevronAt(CodeModel model, int line, FoldHover hover) {
  if (model.folds.at(line) != null) return Chevron.folded;
  if (!hover.overGutter) return Chevron.none;
  return model.foldRanges.startingAt(line) == null
      ? Chevron.none
      : Chevron.open;
}

/// Whether [line] heads a range or a folded block: a chevron shows there
/// on hover, and a press there toggles. O(log F + log Rf).
bool headsFold(CodeModel model, int line) =>
    model.folds.at(line) != null || model.foldRanges.startingAt(line) != null;

/// The box a chevron is drawn in: the fold column's whole width, one row
/// high, on the header's first row whose box y is [top]. The chevron
/// itself is two 1.5 px strokes centred in it. The same box whether the
/// chevron shows or not, so nothing moves when one shows, and the same
/// when folded and open, so a press never moves it.
Rect chevronBox(GutterLayout gutter, double top, double lineHeight) =>
    Rect.fromLTWH(gutter.fold.left, top, gutter.fold.width, lineHeight);

/// The fold column's strip right of a chevron's press box, against the
/// text: a press there is the text's, at its row's start, as a click just
/// left of a line's first character is in other editors.
const double chevronClear = 3;

/// The box a press on a chevron toggles through: [chevronBox] less its
/// last [chevronClear] pixels, which still hold the drawn chevron.
Rect chevronPressBox(GutterLayout gutter, double top, double lineHeight) =>
    Rect.fromLTRB(
      gutter.fold.left,
      top,
      gutter.fold.right - chevronClear,
      top + lineHeight,
    );

/// Whether [x] is in the fold column's strip against the text, where a
/// press places the caret ([chevronClear]).
bool inTextStrip(GutterLayout gutter, double x) =>
    x >= gutter.fold.right - chevronClear && x < gutter.right;

/// Whether piece [i] of [pieces] holds its line's first row, where the
/// line's chevron goes: its line's first piece laid out, and while
/// wrapping its chunk 0. Unwrapped, a long line's chunks share one row,
/// so the first in view holds it, scrolled right or not (B-FOLD-5).
bool holdsChevron(List<RowInView> pieces, int i, {required bool wrap}) {
  final p = pieces[i];
  if (i > 0 && pieces[i - 1].line == p.line) return false;
  return !wrap || p.chunk == 0;
}

/// The chip's width at [metrics]: one code cell for its `…` (the code
/// font is monospaced) and [chipPadding] each side.
double chipWidth(CodeMetrics metrics) =>
    metrics.narrowAdvance + 2 * chipPadding;

/// Where [layout]'s last row ends: its width for a one-row piece that
/// starts at its left edge, else the x its last row's text ends at.
double lastRowEnd(MeasuredLine layout) =>
    layout.rows == 1 && layout.lead == 0 ? layout.widthPx : layout.endX;

/// The chip of [piece] (B.8.2) in box coordinates, or null unless [piece]
/// is a folded header's last piece in view: a pill `lh − 4` high,
/// centred on the header's last row, from that row's line width + 4,
/// holding `…` (U+2026) with 6 px each side, corners
/// `theme.foldChipRadius`. When the pill does not fit in the text area
/// (wrap on), it sits at the start of a row of its own below the header's
/// last row (`chipRow` 1, [chipRowOf]).
Rect? chipBox(RowInView piece, PaintContext context) => chipBoxOf(
  piece,
  context.model,
  context.geometry,
  context.metrics,
  wrap: context.wrap,
);

/// [chipBox] from the parts it reads: [model]'s folds and rows, the
/// frame's [g]eometry and [metrics], and whether lines [wrap].
Rect? chipBoxOf(
  RowInView piece,
  CodeModel model,
  FrameGeometry g,
  CodeMetrics metrics, {
  required bool wrap,
}) {
  if (model.folds.at(piece.line) == null) return null;
  final long = model.rows.longLine(piece.line);
  if (long != null && piece.chunk != long.chunkCount - 1) return null;
  final lh = g.lineHeight;
  final layout = piece.layout;
  final width = chipWidth(metrics);
  final end = lastRowEnd(layout);
  final own = chipRowOf(
    lastRowWidth: end,
    wrapWidth: wrap ? g.wrapWidth : null,
    chipWidth: width,
  );
  final left = g.textLeft + piece.left + (own == 1 ? 0 : end + chipGap);
  final rowTop = piece.top + (layout.rows - 1 + own) * lh;
  return Rect.fromLTWH(left, rowTop + 2, width, math.max(0, lh - 4));
}

/// The chip's fill for [block] (B.8.2): `theme.hit` when
/// `MarkSource.anyIn(header + 1, lastHidden, MarkRole.hit)` holds for any
/// of the view's sources, else the selection's fill when the selection
/// covers the hidden lines, else `theme.foldChip`. The current match
/// never sits in a folded block: revealing it opens the fold (B.8.4).
/// Asks each source once a folded header in view, never once a hidden
/// line.
Color chipFill(FoldedBlock block, PaintContext context) {
  final theme = context.theme;
  final first = block.header + 1;
  final last = block.lastHidden;
  for (final source in context.marks) {
    if (source.anyIn(first, last, MarkRole.hit)) return theme.hit;
  }
  final r = context.model.selection.primary;
  final doc = context.model.doc;
  if (!r.isEmpty &&
      r.start <= doc.lineStart(first) &&
      r.end >= doc.lineEnd(last)) {
    return context.focused ? theme.selection : theme.selectionUnfocused;
  }
  return theme.foldChip;
}

/// Whether a folded header's chip takes a row of its own (1) or sits
/// after its last glyph (0): 1 only when wrapping and the header's last
/// row, [lastRowWidth] px wide, leaves less than the chip's width plus
/// its 4 px gap before [wrapWidth]. Unwrapped (null [wrapWidth]) it is
/// always 0. The row walk writes it with `RowIndex.setChipRow` for a
/// folded header it lays out.
int chipRowOf({
  required double lastRowWidth,
  required double? wrapWidth,
  required double chipWidth,
}) =>
    wrapWidth != null && lastRowWidth + chipGap + chipWidth > wrapWidth ? 1 : 0;

/// The lines a hover over [header]'s chevron tints (B.8.2): the header
/// to its folded block's last hidden line, or to its range's; null when
/// it heads neither.
({int first, int last})? hoverLines(CodeModel model, int header) {
  final folds = model.folds;
  final folded = folds.at(header);
  if (folded != null) return (first: header, last: folded.lastHidden);
  final range = model.foldRanges.startingAt(header);
  return range == null ? null : (first: header, last: range.lastHidden);
}
