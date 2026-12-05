// The chip counts its one paragraph in CodeTextStats, marked for tests so
// hosts never read it (B.15).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:sumi/src/layout/code_metrics.dart';
import 'package:sumi/src/render/fold_geometry.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/widget/stats.dart';
import 'package:sumi/src/widget/theme.dart';

/// Layer 11 of B.3.2: Fold chips: a filled pill holding `…` after a folded
/// header's last glyph (B.8.2), or on a row of its own when it does not
/// fit. The `…` is one paragraph built once per theme and text scaler (a
/// `PaintResources.kept` value) in the first paint that has fold ranges,
/// before anything can fold, so folding builds no paragraph (K10).
final class ChipPainter implements RowPainter {
  /// The painter; it keeps nothing.
  const new();

  @override
  void paint(Canvas canvas, RowsInView rows, PaintContext context) {
    final model = context.model;
    if (model.folds.isEmpty && model.foldRanges.length == 0) return;
    const radius = Radius.circular(CodeTextTheme.foldChipRadius);
    final glyph = context.resources.kept(
      _Ellipsis,
      () => _Ellipsis.build(context.theme, context.metrics),
    );
    for (final p in rows.pieces) {
      final box = chipBox(p, context);
      if (box == null) continue;
      final block = context.model.folds.at(p.line)!;
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, radius),
        Paint()..color = chipFill(block, context),
      );
      glyph.paint(canvas, box);
    }
  }
}

/// What a chip holds (B.8.2): `…` (U+2026), never `⋯` or `...`.
const String chipGlyph = '\u2026';

/// The chip's `…` (U+2026) in `foldChipText` at the code's size.
final class _Ellipsis implements PaintResource {
  factory build(CodeTextTheme theme, CodeMetrics metrics) {
    final style = metrics.style.copyWith(
      color: theme.foldChipText,
      locale: CodeTextTheme.locale,
    );
    final paragraph =
        (ui.ParagraphBuilder(
                style.getParagraphStyle(
                  textDirection: TextDirection.ltr,
                  strutStyle: metrics.strut,
                  locale: style.locale,
                  maxLines: 1,
                ),
              )
              ..pushStyle(style.getTextStyle())
              ..addText(chipGlyph))
            .build()
          ..layout(const ui.ParagraphConstraints(width: double.infinity));
    CodeTextStats.paragraphsBuilt++;
    return _Ellipsis._(paragraph, metrics.lineHeight.toDouble());
  }

  new _(this._paragraph, this._lineHeight);

  final ui.Paragraph _paragraph;
  final double _lineHeight;

  /// Draws the glyph centred in [box], on the row's baseline.
  void paint(Canvas canvas, Rect box) {
    final x = box.center.dx - _paragraph.maxIntrinsicWidth / 2;
    final y = box.center.dy - _lineHeight / 2;
    canvas.drawParagraph(_paragraph, Offset(x, y));
  }

  @override
  void dispose() => _paragraph.dispose();
}
