// The digits count their paragraphs in CodeTextStats, marked for tests so
// hosts never read it (B.15).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:sumi/src/layout/code_metrics.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/widget/stats.dart';
import 'package:sumi/src/widget/theme.dart';

/// The line numbers' glyphs (B.2.7): ten one-digit paragraphs in the
/// `lineNumber` style and ten in `caretLineNumber`'s colour, built once
/// per theme and text scaler (a `PaintResources.kept` value, dropped and
/// disposed on either change), so a frame builds no number paragraph
/// (B-GUT-3). Each is built with the code's forced strut, so a number
/// sits on the text's baseline.
final class Digits implements PaintResource {
  /// The digits of [theme] at [metrics]' size.
  factory build(CodeTextTheme theme, CodeMetrics metrics) {
    final base = theme.lineNumber;
    final size = metrics.textScaler.scale(
      base.fontSize ?? theme.text.fontSize!,
    );
    final style = base.copyWith(fontSize: size, locale: CodeTextTheme.locale);
    return Digits._(
      plain: _ten(style, metrics),
      caret: _ten(style.copyWith(color: theme.caretLineNumber), metrics),
      width: metrics.digitWidth,
    );
  }

  new _({required this._plain, required this._caret, required this.width});

  final List<ui.Paragraph> _plain;
  final List<ui.Paragraph> _caret;

  /// One digit's advance.
  final double width;

  static List<ui.Paragraph> _ten(TextStyle style, CodeMetrics metrics) {
    final paragraph = style.getParagraphStyle(
      textDirection: TextDirection.ltr,
      strutStyle: metrics.strut,
      locale: style.locale,
      maxLines: 1,
    );
    CodeTextStats.paragraphsBuilt += 10;
    return [
      for (var d = 0; d < 10; d++)
        (ui.ParagraphBuilder(paragraph)
              ..pushStyle(style.getTextStyle())
              ..addText('$d'))
            .build()
          ..layout(const ui.ParagraphConstraints(width: double.infinity)),
    ];
  }

  /// Draws [number] right-aligned against [right], its rows' top at [top],
  /// in the caret line's colour when [caret].
  void paint(
    Canvas canvas,
    int number, {
    required double right,
    required double top,
    required bool caret,
  }) {
    final glyphs = caret ? _caret : _plain;
    var x = right;
    var n = number;
    do {
      x -= width;
      canvas.drawParagraph(glyphs[n % 10], Offset(x, top));
      n ~/= 10;
    } while (n > 0);
  }

  @override
  void dispose() {
    for (final p in [..._plain, ..._caret]) {
      p.dispose();
    }
  }
}
