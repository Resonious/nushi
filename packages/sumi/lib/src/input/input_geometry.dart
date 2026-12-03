import 'dart:math' as math;
import 'dart:ui';

import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/pos.dart';

// Where the input method's windows go (B.9.1): the caret's rect, from
// which macOS places the candidate window and the accent popup, and the
// composing range's rect, which Linux and Windows read. Both in the
// render box's coordinates, from the rows the last layout laid out, so a
// frame's geometry costs O(rows in view).

/// The caret's rect at [offset] with [bias], held inside the text area:
/// a caret scrolled out of view, or on a line not laid out, sits at the
/// view's nearest edge, so the candidate window stays on screen.
Rect imeCaretRect(
  RowsInView rows,
  FrameGeometry geometry,
  CodeDocument doc,
  int offset,
  CaretBias bias,
) {
  final rect = _caretIn(rows, geometry, doc, offset, bias);
  final area = geometry.textArea;
  if (rect != null) return _inside(rect, area);
  final lh = geometry.lineHeight;
  final above = !rows.isEmpty && doc.lineAt(offset) < rows.firstLine;
  final top = above ? area.top : math.max(area.top, area.bottom - lh);
  return Rect.fromLTWH(area.left, top, 0, lh);
}

/// The bounding box of [composing]'s boxes on the rows laid out, held
/// inside the text area; the caret's rect at the composing range's end
/// when none of it is laid out.
Rect imeComposingRect(
  RowsInView rows,
  FrameGeometry geometry,
  CodeDocument doc,
  CodeRange composing,
) {
  Rect? box;
  for (final p in rows.pieces) {
    final layout = p.layout;
    final lineStart = doc.lineStart(p.line);
    final from = math.max(composing.start - lineStart, layout.start);
    final to = math.min(
      composing.end - lineStart,
      layout.start + layout.length,
    );
    if (from >= to) continue;
    final origin = Offset(geometry.textLeft + p.left, p.top);
    for (final b in layout.boxesFor(from, to)) {
      final r = b.shift(origin);
      box = box == null ? r : box.expandToInclude(r);
    }
  }
  if (box != null) return _inside(box, geometry.textArea);
  return imeCaretRect(rows, geometry, doc, composing.end, CaretBias.downstream);
}

/// The caret's rect at [offset] on the laid-out piece that holds it
/// (a long line's later chunk at a chunk edge, unless [bias] is
/// upstream); null when its line is not laid out.
Rect? _caretIn(
  RowsInView rows,
  FrameGeometry geometry,
  CodeDocument doc,
  int offset,
  CaretBias bias,
) {
  if (rows.isEmpty) return null;
  final line = doc.lineAt(offset);
  if (line < rows.firstLine || line > rows.lastLine) return null;
  final column = offset - doc.lineStart(line);
  RowInView? at;
  for (final p in rows.pieces) {
    if (p.line != line) continue;
    final layout = p.layout;
    if (column < layout.start || column > layout.start + layout.length) {
      continue;
    }
    at = p;
    if (column < layout.start + layout.length) break;
    if (bias == CaretBias.upstream) break;
  }
  if (at == null) return null;
  return at.layout
      .caretRect(column, bias)
      .shift(Offset(geometry.textLeft + at.left, at.top));
}

/// [rect] moved the least to lie inside [area] (on its edge when wider).
Rect _inside(Rect rect, Rect area) {
  double shift(double lo, double hi, double min, double max) {
    if (lo < min) return min - lo;
    if (hi > max) return math.max(max - hi, min - lo);
    return 0;
  }

  return rect.translate(
    shift(rect.left, rect.right, area.left, area.right),
    shift(rect.top, rect.bottom, area.top, area.bottom),
  );
}
