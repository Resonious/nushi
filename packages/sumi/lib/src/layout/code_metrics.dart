import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:meta/meta.dart';
import 'package:sumi/src/display/wrap_metrics.dart';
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
  // Stub until lane (a): the row height is B.2.1's, the advances are
  // JetBrains Mono's em fractions instead of laid-out widths.
  factory measure(CodeTextTheme theme, TextScaler scaler) {
    final text = theme.text;
    final size = scaler.scale(text.fontSize!);
    final lh = math.max(1, (size * text.height!).round());
    final style = text.copyWith(fontSize: size, locale: theme.locale);
    return CodeMetrics(
      lineHeight: lh,
      fontSize: size,
      narrowAdvance: size * 0.6,
      wideAdvance: size,
      digitWidth: size * 0.6,
      textScaler: scaler,
      style: style,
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
