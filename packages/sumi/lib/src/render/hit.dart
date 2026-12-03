import 'dart:ui';

import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/text/document.dart';

// Hit testing of the render box (B.3.1, B.9.5): where a point in the box
// falls in the text or the gutter. Gestures, the secondary tap and the
// semantics' set-selection action all ask through these.
// Lane (c) fills the bodies; the signatures are frozen at S2.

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
/// nothing is laid out.
TextHit? hitText(
  RowsInView rows,
  FrameGeometry geometry,
  CodeDocument doc,
  Offset local,
) {
  if (rows.isEmpty) return null;
  final lh = geometry.lineHeight;
  var piece = rows.pieces.last;
  for (final p in rows.pieces) {
    if (local.dy < p.top + p.rows * lh) {
      piece = p;
      break;
    }
  }
  final at = piece.layout.offsetAt(
    Offset(local.dx - geometry.textLeft - piece.left, local.dy - piece.top),
  );
  return (offset: doc.lineStart(piece.line) + at.column, bias: at.bias);
}

/// The gutter cell under [local], or null when it is in the text area or
/// on no row.
GutterHit? hitGutter(RowsInView rows, FrameGeometry geometry, Offset local) {
  final g = geometry.gutter;
  if (local.dx >= g.right) return null;
  final lh = geometry.lineHeight;
  for (final p in rows.pieces) {
    if (p.chunk != 0) continue;
    if (local.dy < p.top || local.dy >= p.top + p.rows * lh) continue;
    if (g.fold.contains(Offset(local.dx, 0))) {
      return (line: p.line, part: GutterPart.fold, column: -1);
    }
    for (var i = 0; i < g.columns.length; i++) {
      if (g.columns[i].contains(Offset(local.dx, 0))) {
        return (line: p.line, part: GutterPart.column, column: i);
      }
    }
    return (line: p.line, part: GutterPart.number, column: -1);
  }
  return null;
}
