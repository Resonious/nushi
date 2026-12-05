import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:meta/meta.dart';
import 'package:sumi/src/layout/code_metrics.dart';
import 'package:sumi/src/layout/laid_line.dart';
import 'package:sumi/src/layout/line_layout.dart';
import 'package:sumi/src/render/fold_geometry.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/widget/host.dart';
import 'package:sumi/src/widget/theme.dart';
import 'package:sumi/src/widget/view_place.dart';

// The types RenderCodeText's fixed pipeline hands its seams (B.3.1, B-D22):
// what one layout decided, and what each painter, hit test and the
// semantics read. Frozen at S2: lanes fill the seams, never these.

/// Where the gutter's parts sit, in the box's coordinates (B.4.1).
@immutable
final class GutterLayout {
  /// A gutter whose fold column ends at [right].
  const new({
    required this.columns,
    required this.numbers,
    required this.fold,
    required this.right,
  });

  /// Each host column's box, parallel to `CodeText.gutters`.
  final List<Rect> columns;

  /// The line numbers' box.
  final Rect numbers;

  /// The fold column's box (reserved and empty at S2).
  final Rect fold;

  /// The gutter's right edge: where the text area starts.
  final double right;
}

/// What one layout pass decided about the box's parts (B.2.1, B.4.1).
@immutable
final class FrameGeometry {
  /// The geometry of a box of [size] scrolled to [scrollX], [scrollY].
  const new({
    required this.size,
    required this.padding,
    required this.lineHeight,
    required this.gutter,
    required this.scrollX,
    required this.scrollY,
    this.caretWidth = 0,
  });

  /// The box's size.
  final Size size;

  /// The widget's padding.
  final EdgeInsets padding;

  /// `lh`.
  final double lineHeight;

  /// The gutter.
  final GutterLayout gutter;

  /// The horizontal offset's pixels (0 while wrapping).
  final double scrollX;

  /// The vertical offset's pixels.
  final double scrollY;

  /// The caret's width: room kept right of the text so a caret at a row's
  /// end shows (B.6.2), as `EditableText` keeps it.
  final double caretWidth;

  /// The text area: right of the gutter, inside the horizontal padding,
  /// the box's whole height. Layers 2 to 11 are clipped to it (B.3.2).
  Rect get textArea =>
      Rect.fromLTRB(gutter.right, 0, size.width - padding.right, size.height);

  /// The gutter's area, which layer 12 paints and clips to.
  Rect get gutterArea => Rect.fromLTRB(0, 0, gutter.right, size.height);

  /// The text area's width.
  double get textWidth => textArea.width;

  /// The width lines wrap at: the text area's less the caret's, so a
  /// caret at the end of a full row stays inside the text area.
  double get wrapWidth => math.max(0, textWidth - caretWidth);

  /// Box x of the text's column 0, scrolled.
  double get textLeft => gutter.right - scrollX;

  /// Box y of visual row [row]: `padding.top + row × lh − scrollY`.
  double rowTop(int row) => padding.top + row * lineHeight - scrollY;

  /// Rows in the viewport: `V = ceil(height / lh)`.
  int get viewportRows => (size.height / lineHeight).ceil();

  /// Rows laid out a frame at most: `R = V + 1 + 20` (overscan 10 each
  /// side).
  int get rowBudget => viewportRows + 21;
}

/// One line, or one chunk of a long line, laid out in this frame.
@immutable
final class RowInView {
  /// [layout] with its first row at absolute row [row].
  const new({
    required this.layout,
    required this.row,
    required this.top,
    this.left = 0,
  });

  /// Its paragraphs and geometry.
  final LaidLine layout;

  /// Its first row in the row index's numbering.
  final int row;

  /// Box y of its first row's top.
  final double top;

  /// Its x from the text's column 0: non-zero only for an unwrapped long
  /// line's later chunks, set side by side (B.2.6).
  final double left;

  /// The line.
  int get line => layout.line;

  /// The chunk.
  int get chunk => layout.chunk;

  /// Its rows.
  int get rows => layout.rows;
}

/// The rows one layout laid out, top to bottom, overscan included (at
/// most R rows).
@immutable
final class RowsInView {
  /// [pieces] in order.
  const new(this.pieces);

  /// Nothing laid out.
  static const RowsInView empty = RowsInView([]);

  /// The pieces, top to bottom.
  final List<RowInView> pieces;

  /// Whether nothing is laid out.
  bool get isEmpty => pieces.isEmpty;

  /// The first line laid out; -1 when empty.
  int get firstLine => isEmpty ? -1 : pieces.first.line;

  /// The last line laid out; -1 when empty.
  int get lastLine => isEmpty ? -1 : pieces.last.line;
}

/// Where a layout keeps a line still (B.5.1).
@immutable
final class ScrollAnchor {
  /// Line [line]'s row holding model offset [offset], at viewport y [dy].
  const new({
    required this.line,
    required this.offset,
    required this.dy,
    this.chunk = 0,
    this.rowInChunk = 0,
    this.dx = 0,
  });

  /// The anchor line.
  final int line;

  /// Model offset of the first character of the anchor row.
  final int offset;

  /// The row's y from the viewport's top.
  final double dy;

  /// A long line's chunk (wrapped) or the chunk under the left edge
  /// (unwrapped).
  final int chunk;

  /// The row within the chunk.
  final int rowInChunk;

  /// The anchor chunk's x from the text area's left edge (unwrapped).
  final double dx;
}

/// What the row walk and the anchor read in one layout (B.5.1).
final class LayoutInputs {
  /// The inputs of one layout pass.
  const new({
    required this.model,
    required this.measurer,
    required this.metrics,
    required this.geometry,
    required this.vertical,
    required this.horizontal,
    required this.place,
    required this.wrap,
    required this.focused,
    required this.scrollPastEnd,
  });

  /// The model: document, selection, row index.
  final CodeModel model;

  /// The measurer.
  final LineLayout measurer;

  /// The metrics.
  final CodeMetrics metrics;

  /// The frame's geometry at the offsets' current pixels.
  final FrameGeometry geometry;

  /// The vertical offset.
  final ViewportOffset vertical;

  /// The horizontal offset (fixed at 0 while wrapping).
  final ViewportOffset horizontal;

  /// Pending jumps, reveals and the last known place.
  final ViewPlace place;

  /// Whether lines wrap.
  final bool wrap;

  /// Whether the view has focus.
  final bool focused;

  /// Whether the extent reaches past the last line.
  final bool scrollPastEnd;

  /// The wrap width, or null unwrapped.
  double? get wrapWidth => wrap ? geometry.wrapWidth : null;
}

/// Something a painter keeps that holds native memory (a paragraph).
abstract interface class PaintResource {
  /// Frees it.
  void dispose();
}

/// Per-box scratch the painters share (B.2.7's digits, a frame's marks):
/// painters are stateless, so what they keep lives here, keyed by an
/// object of their own.
final class PaintResources {
  final Map<Object, Object> _kept = {};
  final Map<Object, Object> _frame = {};

  /// The value at [key], made once and kept until [clear] (a theme or text
  /// scale change, or detach).
  T kept<T extends Object>(Object key, T Function() make) =>
      _kept.putIfAbsent(key, make) as T;

  /// The value at [key], made once and kept until the next content
  /// record.
  T frame<T extends Object>(Object key, T Function() make) =>
      _frame.putIfAbsent(key, make) as T;

  /// Starts a content record: drops what [frame] held.
  void newFrame() => _drop(_frame);

  /// Drops everything, disposing what holds native memory.
  void clear() {
    _drop(_frame);
    _drop(_kept);
  }

  static void _drop(Map<Object, Object> values) {
    for (final v in values.values) {
      if (v is PaintResource) v.dispose();
    }
    values.clear();
  }
}

/// What every painter reads in one frame.
final class PaintContext {
  /// The context of one paint.
  const new({
    required this.model,
    required this.theme,
    required this.metrics,
    required this.geometry,
    required this.gutterMetrics,
    required this.marks,
    required this.gutters,
    required this.resources,
    required this.focused,
    required this.readOnly,
    required this.whitespace,
    required this.indentGuides,
    required this.wrap,
    required this.caretVisible,
    this.foldHover = FoldHover.none,
  });

  /// The model: document, selection, folds, indent columns.
  final CodeModel model;

  /// The theme.
  final CodeTextTheme theme;

  /// The metrics.
  final CodeMetrics metrics;

  /// The frame's geometry.
  final FrameGeometry geometry;

  /// What host columns paint by.
  final GutterMetrics gutterMetrics;

  /// The host's range marks.
  final List<MarkSource> marks;

  /// The host's gutter columns, parallel to `geometry.gutter.columns`.
  final List<GutterColumn> gutters;

  /// The box's scratch.
  final PaintResources resources;

  /// Whether the view has focus.
  final bool focused;

  /// Whether the view is read-only.
  final bool readOnly;

  /// Whether whitespace marks are on.
  final bool whitespace;

  /// Whether indent guides are on.
  final bool indentGuides;

  /// Whether lines wrap.
  final bool wrap;

  /// Whether the caret is in its shown half (focused, blink on).
  final bool caretVisible;

  /// Where the pointer is for the fold column and the hover tint (B.8.2).
  final FoldHover foldHover;
}

/// One paint layer of B.3.2, each in its own file under `painters/`. The
/// box clips the canvas to the layer's area before calling it.
abstract interface class RowPainter {
  /// Paints this layer for [rows] onto [canvas] in the box's coordinates.
  void paint(Canvas canvas, RowsInView rows, PaintContext context);
}
