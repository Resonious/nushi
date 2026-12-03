import 'dart:ui';

import 'package:meta/meta.dart';
import 'package:sumi/src/display/line_display.dart';
import 'package:sumi/src/layout/code_metrics.dart';
import 'package:sumi/src/layout/layout_cache.dart';
import 'package:sumi/src/state/model_types.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/widget/theme.dart';

/// The render box's one way to lay out text (B.3.1): `performLayout` asks
/// it for each line, or long-line chunk, in view and never builds a
/// paragraph itself. `LineLayout` implements it over the `LayoutCache`;
/// `StubMeasurer` measures by cells, so rows, scrolling and gestures work
/// before real paragraphs do. Internal; its signature is frozen at S2.
abstract interface class LineMeasurer {
  /// What later layouts draw with; a change of any part makes lookups at
  /// the old values rebuild (B.2.7's key).
  void configure({
    required CodeTextTheme theme,
    required CodeMetrics metrics,
    required int tabSize,
  });

  /// [line]'s piece [chunk] (0 for a line that is not long) laid out at
  /// [width], or unwrapped when [width] is null, from the model's current
  /// document. A hit in the cache builds nothing.
  MeasuredLine layout(int line, {int chunk = 0, double? width});

  /// A transaction landed: the cache is re-keyed in one pass (changed
  /// lines dropped, lines below shifted), counted in
  /// `CodeTextStats.cacheRekeys`.
  void update(CodeUpdate update);

  /// The spans of [lines] changed: their entries rebuild on next lookup.
  void spansChanged(List<int> lines);

  /// Drops every entry, disposing every paragraph (on detach).
  void dispose();

  /// Tests: the paragraph cache behind it; null for a measurer without
  /// one.
  @visibleForTesting
  LayoutCache? get debugCache;
}

/// One line, or one chunk of a long line, as laid out (B.2.5): its
/// display, rows and width, and its geometry in model columns. Columns
/// are UTF-16 offsets in the whole line's model text; coordinates are in
/// the piece's own box, x from its left edge and y from its first row's
/// top.
abstract interface class MeasuredLine {
  /// The line.
  int get line;

  /// The chunk; 0 for a line that is not long.
  int get chunk;

  /// The line's column where this piece starts.
  int get start;

  /// The piece's length in model units.
  int get length;

  /// The piece's display text and column map.
  LineDisplay get display;

  /// Rows it takes (1 when unwrapped).
  int get rows;

  /// Its widest row in pixels.
  double get widthPx;

  /// The x its first row starts at: a wrapped long line's chunk goes on
  /// along the row its previous chunk ends on (B.2.4); 0 otherwise.
  double get lead;

  /// The x its last row's text ends at, trailing spaces included: where
  /// the next chunk of a wrapped long line goes on.
  double get endX;

  /// Boxes of columns [from] to [to], each one row high (B.6.1), in order.
  List<Rect> boxesFor(int from, int to);

  /// The column nearest [local] (a full-width glyph's left half before
  /// it, its right half after) and the caret bias for a row end.
  ({int column, CaretBias bias}) offsetAt(Offset local);

  /// The caret at [column], one row high; at a wrap edge [bias] picks the
  /// row (B.6.2).
  Rect caretRect(int column, CaretBias bias);

  /// Draws the plain paragraph with its top left at [origin].
  void paint(Canvas canvas, Offset origin);

  /// Draws the ink paragraph for [fill] (B.3.3): the plain paragraph's
  /// runs with `inkOn` colours, or the plain one when no run's ink changes
  /// on that fill.
  void paintInk(Canvas canvas, Offset origin, Color fill);
}
