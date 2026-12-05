// The measure counts its work in CodeTextStats, marked for tests so hosts
// never read it (B.15).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:meta/meta.dart';
import 'package:sumi/src/display/wrap_metrics.dart';
import 'package:sumi/src/widget/stats.dart';
import 'package:sumi/src/widget/theme.dart';

/// The vertical grid and the advances one view lays out with (B.2.1,
/// B.2.3): the row height `lh`, the scaled code size, the forced strut,
/// and the advances of `'0'` and `'漢'` that the row estimate takes.
/// Internal.
@immutable
final class CodeMetrics {
  /// Metrics from measured values.
  const new({
    required this.lineHeight,
    required this.fontSize,
    required this.narrowAdvance,
    required this.wideAdvance,
    required this.digitWidth,
    required this.textScaler,
    required this.style,
    required this.strut,
  });

  /// The metrics of [theme] under [scaler]: `lh = round(scaled size ×
  /// height)`, at least 1, and the advances laid out once per (family,
  /// fallback chain, size, scaler), counted in
  /// `CodeTextStats.wideFactorMeasured`.
  factory measure(CodeTextTheme theme, TextScaler scaler) {
    final text = theme.text;
    final size = scaler.scale(text.fontSize!);
    final lh = math.max(1, (size * text.height!).round());
    final advances = _Advances.of(theme, scaler);
    return CodeMetrics(
      lineHeight: lh,
      fontSize: size,
      narrowAdvance: advances.narrow,
      wideAdvance: advances.wide,
      digitWidth: advances.digit,
      textScaler: scaler,
      // Runs take the strut's height too, so no run asks for more (B.2.3).
      style: text.copyWith(
        fontSize: size,
        height: lh / size,
        locale: CodeTextTheme.locale,
      ),
      strut: StrutStyle(
        fontFamily: text.fontFamily,
        fontFamilyFallback: text.fontFamilyFallback,
        fontSize: size,
        height: lh / size,
        leading: 0,
        forceStrutHeight: true,
      ),
    );
  }

  /// `lh`: every visual row's height in logical pixels.
  final int lineHeight;

  /// The code size after the text scaler.
  final double fontSize;

  /// The advance of `'0'`.
  final double narrowAdvance;

  /// The advance of `'漢'` through the fallback chain.
  final double wideAdvance;

  /// A line-number digit's width.
  final double digitWidth;

  /// The scaler the size came from.
  final TextScaler textScaler;

  /// The theme's text at the scaled size, with the theme's locale: every
  /// paragraph's style.
  final TextStyle style;

  /// The forced strut every paragraph is built with (B.2.3).
  final StrutStyle strut;

  /// The row estimate's inputs at text width [width].
  WrapMetrics wrapMetrics({required bool wrap, required double width}) =>
      WrapMetrics(
        wrap: wrap,
        width: width,
        narrowAdvance: narrowAdvance,
        wideAdvance: wideAdvance,
      );

  @override
  bool operator ==(Object other) =>
      other is CodeMetrics &&
      other.lineHeight == lineHeight &&
      other.fontSize == fontSize &&
      other.narrowAdvance == narrowAdvance &&
      other.wideAdvance == wideAdvance &&
      other.digitWidth == digitWidth &&
      other.textScaler == textScaler &&
      other.style == style &&
      other.strut == strut;

  @override
  int get hashCode => Object.hash(
    lineHeight,
    fontSize,
    narrowAdvance,
    wideAdvance,
    digitWidth,
    textScaler,
    style,
    strut,
  );
}

/// The three measured widths, laid out once per measuring style (B.2.3).
final class _Advances {
  const new({required this.narrow, required this.wide, required this.digit});

  /// The widths of [theme]'s faces under [scaler], measured once.
  factory of(CodeTextTheme theme, TextScaler scaler) {
    if (CodeTextStats.wideFactorMeasured == 0) _measured.clear();
    _watchFonts();
    final text = theme.text;
    final code = _bare(text, scaler, CodeTextTheme.locale);
    final numbers = _bare(
      text.merge(theme.lineNumber),
      scaler,
      CodeTextTheme.locale,
    );
    return _measured.putIfAbsent((code, numbers), () {
      CodeTextStats.wideFactorMeasured++;
      return _Advances(
        narrow: _width('0', code),
        wide: _width('漢', code),
        digit: _width('0', numbers),
      );
    });
  }

  final double narrow;
  final double wide;
  final double digit;

  /// Measured widths by (code style, number style), both without colour,
  /// so only a font, size or scaler change measures again. Shared by every
  /// view; dropped when the system's fonts change, and when the stats are
  /// reset (each test counts its own measurements, B-STRUT-2).
  static final Map<(TextStyle, TextStyle), _Advances> _measured = {};
  static bool _watchingFonts = false;

  static void _watchFonts() {
    if (_watchingFonts) return;
    _watchingFonts = true;
    PaintingBinding.instance.systemFonts.addListener(_measured.clear);
  }

  /// [style]'s face at its scaled size: what a glyph's advance depends on.
  static TextStyle _bare(TextStyle style, TextScaler scaler, Locale locale) =>
      TextStyle(
        fontFamily: style.fontFamily,
        fontFamilyFallback: style.fontFamilyFallback,
        fontSize: scaler.scale(style.fontSize!),
        fontWeight: style.fontWeight,
        fontStyle: style.fontStyle,
        fontFeatures: style.fontFeatures,
        fontVariations: style.fontVariations,
        locale: locale,
      );

  static double _width(String glyph, TextStyle style) {
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textDirection: ui.TextDirection.ltr,
              locale: style.locale,
            ),
          )
          ..pushStyle(style.getTextStyle())
          ..addText(glyph);
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
    final width = paragraph.maxIntrinsicWidth;
    paragraph.dispose();
    return width;
  }
}
