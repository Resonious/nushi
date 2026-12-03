import 'dart:ui';

import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/text/document.dart';

// Hit testing of the render box (B.3.1, B.9.5): where a point in the box
// falls in the text or the gutter. Gestures, the secondary tap and the
// semantics' set-selection action all ask through these.

/// A document offset and the caret bias for a row end (B.6.2).
typedef TextHit = ({int offset, CaretBias bias});

/// What part of the gutter a point is over.
enum GutterPart {
  /// A host column: [GutterHit]'s `column` is its index.
  column,

  /// The line numbers.
  number,

  /// The fold column.
  fold,
}

/// A line's cell in the gutter.
typedef GutterHit = ({int line, GutterPart part, int column});

/// The nearest caret position to [local] (box coordinates) in [rows]: a
/// point above the first row takes it, below the last the last; null when
/// nothing is laid out. Of an unwrapped long line's chunks side by side,
/// the one under the point's x; on a row a wrapped long line's chunk
/// shares with the one before it, that chunk from its lead on (B.2.4). A
/// point past a row's last glyph, or in its trailing spaces, on a row
/// that is not its line's last puts the caret at that row's end, drawn
/// there (`upstream`, B.6.2).
TextHit? hitText(
  RowsInView rows,
  FrameGeometry geometry,
  CodeDocument doc,
  Offset local,
) {
  if (rows.isEmpty) return null;
  final lh = geometry.lineHeight;
  final pieces = rows.pieces;
  var at = pieces.length - 1;
  for (var i = 0; i < pieces.length; i++) {
    if (local.dy < pieces[i].top + pieces[i].rows * lh) {
      at = i;
      break;
    }
  }
  final x = local.dx - geometry.textLeft;
  // Later chunks on the same rows sit to the right (B.2.4, B.2.6).
  while (at + 1 < pieces.length &&
      pieces[at + 1].line == pieces[at].line &&
      (pieces[at + 1].top == pieces[at].top ||
          pieces[at + 1].top <= local.dy) &&
      x >= pieces[at + 1].left + pieces[at + 1].layout.lead) {
    at++;
  }
  final piece = pieces[at];
  final layout = piece.layout;
  final point = Offset(x - piece.left, local.dy - piece.top);
  final hit = layout.offsetAt(point);
  final lineStart = doc.lineStart(piece.line);
  var column = hit.column;
  var bias = hit.bias;
  final row = (point.dy / lh).floor().clamp(0, layout.rows - 1);
  final lastPiece =
      at + 1 == pieces.length || pieces[at + 1].line != piece.line;
  if (bias == CaretBias.downstream && (row < layout.rows - 1 || !lastPiece)) {
    // In the row's trailing spaces at a wrap, or on its last glyph: the
    // row's end.
    final end = layout.offsetAt(Offset(1e9, (row + 0.5) * lh));
    final rest = end.column > column
        ? doc.slice(lineStart + column, lineStart + end.column)
        : '';
    if (end.column >= column && rest.trim().isEmpty) {
      column = end.column;
      bias = CaretBias.upstream;
    }
  }
  return (offset: lineStart + column, bias: bias);
}

/// The gutter cell under [local], or null when it is in the text area or
/// on no row. A long line's later chunks count as its rows.
GutterHit? hitGutter(RowsInView rows, FrameGeometry geometry, Offset local) {
  final g = geometry.gutter;
  if (local.dx >= g.right) return null;
  final lh = geometry.lineHeight;
  for (final p in rows.pieces) {
    if (local.dy < p.top || local.dy >= p.top + p.rows * lh) continue;
    if (g.fold.contains(Offset(local.dx, g.fold.top))) {
      return (line: p.line, part: GutterPart.fold, column: -1);
    }
    for (var i = 0; i < g.columns.length; i++) {
      final column = g.columns[i];
      if (column.contains(Offset(local.dx, column.top))) {
        return (line: p.line, part: GutterPart.column, column: i);
      }
    }
    return (line: p.line, part: GutterPart.number, column: -1);
  }
  return null;
}
