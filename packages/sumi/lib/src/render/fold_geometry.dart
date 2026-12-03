import 'dart:ui';

import 'package:meta/meta.dart';
import 'package:sumi/src/fold/fold_state.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/state/model.dart';

// What the fold view draws and where (B.8.2), read by the chevron, hover
// and chip painters, the fold hit tests and the row walk alike, so a
// press lands exactly on what was drawn. Signatures frozen at S3's
// freeze; the S3 fold view lane fills the bodies.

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

/// What [line]'s chevron shows under [hover]: [Chevron.folded] when
/// `model.folds.at(line)` is a folded block (whatever the pointer does),
/// [Chevron.open] when `model.foldRanges.startingAt(line)` is a range and
/// the pointer is over the gutter, else [Chevron.none]. O(log F + log Rf),
/// never a walk over the file.
Chevron chevronAt(CodeModel model, int line, FoldHover hover) => Chevron.none;

/// The box a chevron is drawn in and pressed through: the fold column's
/// whole width, one row high, on the header's first row whose box y is
/// [top]. The chevron itself is two 1.5 px strokes centred in it. The
/// same box whether the chevron shows or not, so nothing moves when one
/// shows, and the same when folded and open, so a press never moves it.
Rect chevronBox(GutterLayout gutter, double top, double lineHeight) =>
    Rect.zero;

/// The chip of [piece] (B.8.2) in box coordinates, or null unless [piece]
/// is a folded header's last piece in view: a pill `lh − 4` high,
/// centred on the header's last row, from that row's line width + 4,
/// holding `…` (U+2026) with 6 px each side, corners
/// `theme.foldChipRadius`. When the pill does not fit in the text area
/// (wrap on), it sits at the start of a row of its own below the header's
/// last row (`chipRow` 1, [chipRowOf]).
Rect? chipBox(RowInView piece, PaintContext context) => null;

/// The chip's fill for [block] (B.8.2): `theme.current` when the current
/// match lies in its hidden lines, else `theme.hit` when
/// `MarkSource.anyIn(header + 1, lastHidden, MarkRole.hit)` holds for any
/// of the view's sources, else the selection's fill when the selection
/// covers the hidden lines, else `theme.foldChip`. Asks each source once
/// a folded header in view, never once a hidden line.
Color chipFill(FoldedBlock block, PaintContext context) =>
    context.theme.foldChip;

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
}) => 0;
