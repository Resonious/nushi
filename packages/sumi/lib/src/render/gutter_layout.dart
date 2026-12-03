import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/widget/host.dart';
import 'package:sumi/src/widget/theme.dart';

// The gutter's half of RenderCodeText.performLayout (B.4): its columns'
// x, and the host overlays built for the rows in view in the same layout.
// Lane (d) fills the bodies; the signatures are frozen at S2.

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
/// one), the `after` columns padded to `theme.numberGap`, then the fold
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
  x = math.max(x, afterStart + theme.numberGap);
  final fold = Rect.fromLTWH(x, 0, theme.foldColumn, height);
  return GutterLayout(
    columns: columns,
    numbers: numbers,
    fold: fold,
    right: fold.right,
  );
}

/// The host columns' rows for [rows] (a line's rows together, its number
/// on the first).
List<GutterRow> gutterRows(RowsInView rows, PaintContext context) => const [];

/// The overlays `context.gutters` want over [rows], built by the box's
/// element in this layout (B-GUT-2).
List<GutterOverlay> gutterOverlays(RowsInView rows, PaintContext context) =>
    const [];
