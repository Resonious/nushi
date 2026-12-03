import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/scroll/anchors.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/text/pos.dart';

// The geometry questions a reveal, a jump and the host ask of the last
// layout (B.5.2, B.5.3, B.12.2), answered from its rows in the box's
// coordinates, which are the viewport's.

/// The boxes of a range's first row and last row, from [start] to [end],
/// when both ends are laid out in [rows]; null otherwise.
({Rect first, Rect last})? rangeRows(
  RowsInView rows,
  FrameGeometry geometry,
  CodePos start,
  CodePos end,
) {
  Rect? first;
  Rect? last;
  for (final p in rows.pieces) {
    final from = p.layout.start;
    final to = from + p.layout.length;
    final origin = Offset(geometry.textLeft + p.left, p.top);
    if (first == null && p.line == start.line && start.column <= to) {
      final stop = end.line == start.line ? math.min(end.column, to) : to;
      final boxes = p.layout.boxesFor(start.column, stop);
      first = boxes.isEmpty
          ? caretInRows(RowsInView([p]), geometry, start.line, start.column)
          : boxes.first.shift(origin);
    }
    if (p.line == end.line && end.column >= from && end.column <= to) {
      final begin = start.line == end.line
          ? math.max(start.column, from)
          : from;
      final boxes = p.layout.boxesFor(begin, end.column);
      last = boxes.isEmpty
          ? caretInRows(RowsInView([p]), geometry, end.line, end.column)
          : boxes.last.shift(origin);
    }
  }
  if (first == null || last == null) return null;
  return (first: first, last: last);
}

/// Whether [caret] sits wholly inside the viewport, its x inside the text
/// area.
bool insideView(Rect caret, FrameGeometry geometry) {
  final area = geometry.textArea;
  return caret.top >= 0 &&
      caret.bottom <= geometry.size.height &&
      caret.left >= area.left &&
      caret.left <= area.right;
}

/// Whether a range's first and last rows are inside the viewport and
/// clear of [clearOf] (B.5.3 step 2).
bool shownClear(
  ({Rect first, Rect last}) rects,
  FrameGeometry geometry,
  Rect? clearOf,
) {
  final h = geometry.size.height;
  final area = geometry.textArea;
  final inside =
      rects.first.top >= 0 &&
      rects.last.bottom <= h &&
      rects.first.left >= area.left &&
      rects.first.left <= area.right;
  if (!inside) return false;
  return clearOf == null ||
      !(rects.first.overlaps(clearOf) || rects.last.overlaps(clearOf));
}

/// Whether a reveal of a range starting on [line] lands at scroll 0 with
/// its rows still under [clearOf] (B.5.3 step 4): the host then makes room
/// above. Rows not laid out are placed by the row index.
bool needsRoom(
  CodeModel model,
  FrameGeometry geometry,
  ({Rect first, Rect last})? rects,
  int line,
  double at,
  Rect clearOf,
) {
  final g = geometry;
  final ({Rect first, Rect last}) atZero;
  if (rects != null) {
    atZero = (
      first: rects.first.translate(0, g.scrollY),
      last: rects.last.translate(0, g.scrollY),
    );
  } else {
    final top = g.padding.top + model.rows.rowOfLine(line) * g.lineHeight;
    final row = Rect.fromLTRB(
      g.textArea.left,
      top,
      g.textArea.right,
      top + g.lineHeight,
    );
    atZero = (first: row, last: row);
  }
  final target = atZero.first.top - (at * g.size.height).roundToDouble();
  if (target > 0) return false;
  return atZero.first.overlaps(clearOf) || atZero.last.overlaps(clearOf);
}

/// The rows of lines [first] to [last] in view, clipped to the viewport
/// and spanning the text area; null when none is in view.
Rect? linesRect(RowsInView rows, FrameGeometry geometry, int first, int last) {
  final h = geometry.size.height;
  final lh = geometry.lineHeight;
  double? top;
  double? bottom;
  for (final p in rows.pieces) {
    if (p.line < first || p.line > last) continue;
    final a = p.top;
    final b = p.top + p.rows * lh;
    if (b <= 0 || a >= h) continue;
    top = top == null ? a : math.min(top, a);
    bottom = bottom == null ? b : math.max(bottom, b);
  }
  if (top == null || bottom == null) return null;
  final area = geometry.textArea;
  return Rect.fromLTRB(
    area.left,
    math.max(0.0, top),
    area.right,
    math.min(h, bottom),
  );
}

/// Opens every fold hiding [line] (B.8.4).
void openFoldsAt(CodeModel model, int line) {
  for (var i = 0; i < 64 && model.folds.isHidden(line); i++) {
    if (!model.unfold(line)) break;
  }
}
