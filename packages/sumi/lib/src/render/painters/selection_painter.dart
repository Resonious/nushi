import 'dart:math' as math;
import 'dart:ui';

import 'package:sumi/src/layout/line_measurer.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/unicode/clusters.dart';

/// Layer 5 of B.3.2: The selection fill (`selection`, or
/// `selectionUnfocused` without focus): boxes one row high, a selected
/// break reaching the text area's right edge (B.6.1). Only rows in view
/// are asked, and a row's boxes are drawn as one rect.
final class SelectionPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    final range = context.model.selection.primary;
    if (range.isEmpty || rows.isEmpty) return;
    final theme = context.theme;
    final paint = Paint()
      ..color = context.focused ? theme.selection : theme.selectionUnfocused;
    for (final rect in selectionRects(rows, context, range.start, range.end)) {
      canvas.drawRect(rect, paint);
    }
  }
}

/// The selection's boxes from [start] to [end] (document offsets) over
/// [rows], one per row, in the box's coordinates. An end inside a cluster
/// widens to its edges (research-unicode-cjk Q5); a selected break
/// stretches its line's last row to the text area's right edge (B-D8).
List<Rect> selectionRects(
  RowsInView rows,
  PaintContext context,
  int start,
  int end,
) {
  final doc = context.model.doc;
  final g = context.geometry;
  final lh = g.lineHeight;
  final out = <Rect>[];
  for (var i = 0; i < rows.pieces.length; i++) {
    final p = rows.pieces[i];
    final layout = p.layout;
    final lineStart = doc.lineStart(p.line);
    final lineLength = doc.lineLength(p.line);
    final from = math.max(start - lineStart, layout.start);
    final to = math.min(end - lineStart, layout.start + layout.length);
    final isLast =
        i + 1 == rows.pieces.length || rows.pieces[i + 1].line != p.line;
    final breakSelected =
        isLast &&
        p.line + 1 < doc.lineCount &&
        start <= lineStart + lineLength &&
        end > lineStart + lineLength;
    if (from > to || (from == to && !breakSelected)) continue;
    final origin = Offset(g.textLeft + p.left, p.top);
    final boxes = from < to
        ? layout.boxesFor(_widenBack(layout, from), _widenForward(layout, to))
        : <Rect>[layout.caretRect(to, CaretBias.downstream)];
    final byRow = <int, Rect>{};
    for (final b in boxes) {
      final row = (b.top / lh).round();
      final r = Rect.fromLTRB(b.left, row * lh, b.right, (row + 1) * lh);
      final had = byRow[row];
      byRow[row] = had == null ? r : had.expandToInclude(r);
    }
    final ordered = byRow.keys.toList()..sort();
    for (final row in ordered) {
      var r = byRow[row]!.shift(origin);
      if (from == to) r = Rect.fromLTRB(r.left, r.top, r.left, r.bottom);
      if (breakSelected && row == ordered.last) {
        r = Rect.fromLTRB(r.left, r.top, g.textArea.right, r.bottom);
      }
      out.add(r);
    }
  }
  return out;
}

/// [column] moved back to the start of the cluster holding it.
int _widenBack(MeasuredLine layout, int column) {
  final shown = layout.display.text;
  final d = layout.display.toDisplay(column - layout.start);
  if (d <= 0 || d >= shown.length || isClusterBoundary(shown, d)) {
    return column;
  }
  return layout.start +
      layout.display.toModel(previousClusterBoundary(shown, d));
}

/// [column] moved forward to the end of the cluster holding it.
int _widenForward(MeasuredLine layout, int column) {
  final shown = layout.display.text;
  final d = layout.display.toDisplay(column - layout.start);
  if (d <= 0 || d >= shown.length || isClusterBoundary(shown, d)) {
    return column;
  }
  return layout.start +
      layout.display.toModel(nextClusterBoundary(shown, d), roundUp: true);
}
