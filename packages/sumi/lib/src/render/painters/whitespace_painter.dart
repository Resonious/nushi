import 'dart:math' as math;
import 'dart:ui';

import 'package:sumi/src/display/line_display.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/paint/pieces.dart';

/// Layer 9 of B.3.2: Whitespace marks when on, and special marks always
/// (B.2.5, B-PAINT-8): a dot per space, an arrow per tab, an outlined
/// square per U+3000, an open circle per U+00A0, a filled box per control,
/// separator or bidi character, a bar per zero-width one.
///
/// Each mark is one draw call at its character's laid-out box, so it
/// follows the paragraph's x and never enters the text.
final class WhitespacePainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    final g = context.geometry;
    final doc = context.model.doc;
    for (final piece in rows.pieces) {
      final sight = columnsInSight(piece, g, doc, wrap: context.wrap);
      if (sight == null) continue;
      _specials(canvas, piece, sight, context);
      if (context.whitespace) {
        _whitespace(canvas, piece, pieceText(doc, piece), sight, context);
      }
    }
  }

  static void _specials(
    Canvas canvas,
    RowInView piece,
    ({int from, int to}) sight,
    PaintContext context,
  ) {
    final specials = piece.layout.display.specials;
    if (specials.isEmpty) return;
    final theme = context.theme;
    final g = context.geometry;
    final lh = g.lineHeight;
    final start = piece.layout.start;
    final ink = Paint()..color = theme.special;
    for (final s in specials) {
      final column = start + s.column;
      if (column < sight.from || column >= sight.to) continue;
      final at = _cell(piece, g, column);
      if (at == null) continue;
      if (s.kind == SpecialKind.zeroWidth) {
        final h = lh * 0.6;
        canvas.drawRect(
          Rect.fromLTWH(at.left - 1, at.top + (lh - h) / 2, 2, h),
          ink,
        );
        continue;
      }
      final box = Rect.fromLTRB(at.left, at.top + 2, at.right, at.top + lh - 2);
      canvas
        ..drawRect(box, Paint()..color = theme.specialFill)
        ..drawRect(
          box.deflate(0.75),
          Paint()
            ..color = theme.special
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
    }
  }

  static void _whitespace(
    Canvas canvas,
    RowInView piece,
    String text,
    ({int from, int to}) sight,
    PaintContext context,
  ) {
    final g = context.geometry;
    final start = piece.layout.start;
    final size = context.metrics.fontSize;
    final fill = Paint()..color = context.theme.whitespace;
    final stroke = Paint()
      ..color = context.theme.whitespace
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final from = math.max(0, sight.from - start);
    final to = math.min(text.length, sight.to - start);
    for (var i = from; i < to; i++) {
      final unit = text.codeUnitAt(i);
      if (unit != 0x20 && unit != 0x09 && unit != 0x3000 && unit != 0xA0) {
        continue;
      }
      final box = _cell(piece, g, start + i);
      if (box == null) continue;
      final mid = box.center;
      switch (unit) {
        case 0x20:
          canvas.drawCircle(mid, math.max(1, size * 0.09), fill);
        case 0x09:
          canvas.drawPath(_arrow(box, size), stroke);
        case 0x3000:
          final side = math.min(box.width, box.height) - 1;
          canvas.drawRect(
            Rect.fromCenter(center: mid, width: side, height: side),
            stroke,
          );
        default:
          canvas.drawCircle(mid, math.max(1.5, size * 0.15), stroke);
      }
    }
  }

  /// The box of [column]'s character: its widest row's rect, for one
  /// that a wrap edge splits.
  static Rect? _cell(RowInView piece, FrameGeometry g, int column) {
    final boxes = boxesIn(piece, g, column, column + 1);
    if (boxes.isEmpty) return null;
    return boxes.reduce((a, b) => b.width > a.width ? b : a);
  }

  /// A right arrow across a tab's [box]: a shaft and a head, one path.
  static Path _arrow(Rect box, double size) {
    final y = box.center.dy;
    final left = box.left + size * 0.2;
    final right = math.max(left + 2, box.right - size * 0.2);
    final head = size * 0.25;
    return Path()
      ..moveTo(left, y)
      ..lineTo(right, y)
      ..moveTo(right - head, y - head)
      ..lineTo(right, y)
      ..lineTo(right - head, y + head);
  }
}
