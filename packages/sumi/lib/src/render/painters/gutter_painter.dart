import 'dart:ui';

import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/gutter_layout.dart';
import 'package:sumi/src/render/paint/digits.dart';
import 'package:sumi/src/render/painters/fold_chevron_painter.dart';
import 'package:sumi/src/widget/host.dart';

/// Layer 12 of B.3.2: The gutter: its background, the `before` columns,
/// line numbers (from digit paragraphs built once per theme and scaler,
/// B.2.7), the `after` columns and the fold column's chevrons
/// ([FoldChevronPainter]).
///
/// The background is `theme.background` over the gutter's whole area, so
/// text scrolled sideways never shows under it (B-PAINT-6).
final class GutterPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    final g = context.geometry;
    canvas.drawRect(g.gutterArea, Paint()..color = context.theme.background);
    final cells = gutterRows(rows, context);
    _columns(canvas, GutterSide.before, cells, context);
    _numbers(canvas, cells, context);
    _columns(canvas, GutterSide.after, cells, context);
    const FoldChevronPainter().paint(canvas, rows, context);
  }

  static void _columns(
    Canvas canvas,
    GutterSide side,
    List<GutterRow> cells,
    PaintContext context,
  ) {
    final rects = context.geometry.gutter.columns;
    for (final (i, column) in context.gutters.indexed) {
      if (column.side != side) continue;
      canvas
        ..save()
        ..clipRect(rects[i]);
      column.paint(canvas, rects[i], cells, context.gutterMetrics);
      canvas.restore();
    }
  }

  static void _numbers(
    Canvas canvas,
    List<GutterRow> cells,
    PaintContext context,
  ) {
    if (cells.isEmpty) return;
    final digits = context.resources.kept(
      Digits,
      () => Digits.build(context.theme, context.metrics),
    );
    final right = context.geometry.gutter.numbers.right;
    for (final row in cells) {
      digits.paint(
        canvas,
        row.line + 1,
        right: right,
        top: row.top,
        caret: row.hasCaret,
      );
    }
  }
}
