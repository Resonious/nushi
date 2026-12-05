import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/widget/host.dart';
import 'package:sumi/src/widget/theme.dart';

// The gutter's half of RenderCodeText.performLayout (B.4): its columns'
// x, and the host overlays built for the rows in view in the same layout.
// The signatures are frozen at S2.

/// A host overlay to build over `row`'s cell of `column`: `key` is stable
/// for the same column and line across frames.
typedef GutterOverlay = ({
  Object key,
  GutterColumn column,
  GutterRow row,
  Rect cell,
});

/// The gutter's columns left to right (B.4.1): `padding.left`, the
/// `before` columns, the numbers (`digits(lineCount)` digits, at least
/// one), the `after` columns padded to `CodeTextTheme.numberGap`, then the fold
/// column, always reserved. `widthFor` is asked once a call.
GutterLayout layOutGutter({
  required List<GutterColumn> gutters,
  required GutterMetrics metrics,
  required CodeTextTheme theme,
  required EdgeInsets padding,
  required double height,
}) {
  final widths = [for (final c in gutters) c.widthFor(metrics)];
  final columns = List<Rect>.filled(gutters.length, Rect.zero);
  var x = padding.left;
  for (var i = 0; i < gutters.length; i++) {
    if (gutters[i].side != GutterSide.before) continue;
    columns[i] = Rect.fromLTWH(x, 0, widths[i], height);
    x += widths[i];
  }
  final digits = math.max(1, '${metrics.lineCount}'.length);
  final numbers = Rect.fromLTWH(x, 0, digits * metrics.column, height);
  x = numbers.right;
  final afterStart = x;
  for (var i = 0; i < gutters.length; i++) {
    if (gutters[i].side != GutterSide.after) continue;
    columns[i] = Rect.fromLTWH(x, 0, widths[i], height);
    x += widths[i];
  }
  x = math.max(x, afterStart + CodeTextTheme.numberGap);
  final fold = Rect.fromLTWH(x, 0, CodeTextTheme.foldColumn, height);
  return GutterLayout(
    columns: columns,
    numbers: numbers,
    fold: fold,
    right: fold.right,
  );
}

/// The host columns' rows for [rows] (a line's rows together, its number
/// on the first): one per line laid out, its cell from its first row down
/// all its rows, a folded header's carrying its last hidden line.
List<GutterRow> gutterRows(RowsInView rows, PaintContext context) {
  if (rows.isEmpty) return const [];
  final model = context.model;
  final lh = context.geometry.lineHeight;
  final caretLine = model.doc.lineAt(model.selection.primary.head);
  final out = <GutterRow>[];
  var i = 0;
  final pieces = rows.pieces;
  while (i < pieces.length) {
    final line = pieces[i].line;
    final top = pieces[i].top;
    var bottom = top;
    // A long line's chunks may share a row (B.2.4): the line's rows run
    // to its lowest piece's bottom.
    for (; i < pieces.length && pieces[i].line == line; i++) {
      bottom = math.max(bottom, pieces[i].top + pieces[i].rows * lh);
    }
    out.add(
      GutterRow(
        line: line,
        lastLine: model.folds.at(line)?.lastHidden ?? line,
        top: top,
        height: bottom - top,
        lineHeight: lh,
        hasCaret: line == caretLine,
      ),
    );
  }
  return out;
}

/// The overlays `context.gutters` want over [rows], built by the box's
/// element in this layout (B-GUT-2): one per column and row, keyed by the
/// column and the line; a column whose `cellOverlay` gives null builds
/// nothing there.
List<GutterOverlay> gutterOverlays(RowsInView rows, PaintContext context) {
  final gutters = context.gutters;
  if (gutters.isEmpty) return const [];
  final columns = context.geometry.gutter.columns;
  final cells = gutterRows(rows, context);
  return [
    for (final (i, column) in gutters.indexed)
      for (final row in cells)
        (
          key: (column, row.line),
          column: column,
          row: row,
          cell: Rect.fromLTWH(
            columns[i].left,
            row.top,
            columns[i].width,
            row.height,
          ),
        ),
  ];
}
