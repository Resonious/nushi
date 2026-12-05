// The builder counts its work in CodeTextStats, marked for tests so hosts
// never read it (B.15).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:sumi/src/display/line_display.dart';
import 'package:sumi/src/highlight/syntax_engine.dart';
import 'package:sumi/src/layout/code_metrics.dart';
import 'package:sumi/src/widget/stats.dart';
import 'package:sumi/src/widget/theme.dart';

/// One styled run of a display string: units `start` to `end` in span
/// style `style` (an index into the theme's span styles).
typedef StyleRun = ({int start, int end, int style});

/// The runs of [display] from [spans], given in units of the piece's
/// model text of [length] units and mapped through the display's column
/// map; text between runs is plain. Empty when [spans] is null.
List<StyleRun> styleRuns(LineDisplay display, LineSpans? spans, int length) {
  if (spans == null) return const [];
  final runs = <StyleRun>[];
  for (var i = 0; i + 2 < spans.length; i += 3) {
    final from = spans[i].clamp(0, length);
    final to = (spans[i] + spans[i + 1]).clamp(from, length);
    final start = display.toDisplay(from);
    final end = display.toDisplay(to);
    if (end > start) runs.add((start: start, end: end, style: spans[i + 2]));
  }
  return runs;
}

/// The units a paragraph's lead placeholder takes before its text.
int leadUnits(double lead) => lead > 0 ? 1 : 0;

/// The text styles one view draws code with: the plain style and one per
/// span style, at the metrics' scaled size, each with the theme's locale
/// (B.2.3). A style id past the theme's list draws plain (B-THEME-3).
final class CodeStyles {
  /// The styles of [theme] at [metrics].
  new(this.theme, this.metrics)
    : plain = metrics.style,
      _spans = [
        for (final s in theme.spanStyles)
          metrics.style.copyWith(
            color: s.color,
            fontStyle: s.italic ? FontStyle.italic : null,
            fontWeight: s.bold ? FontWeight.bold : null,
          ),
      ];

  /// The theme.
  final CodeTextTheme theme;

  /// The metrics.
  final CodeMetrics metrics;

  /// Text outside every span.
  final TextStyle plain;

  final List<TextStyle> _spans;

  /// The style of span style [id].
  TextStyle of(int id) => id >= 0 && id < _spans.length ? _spans[id] : plain;

  /// Whether `inkOn` changes any ink [runs] draw with on the opaque
  /// [fill]; text without a colour keeps the paragraph's default.
  bool inkChanges(List<StyleRun> runs, int length, Color fill) {
    bool changes(TextStyle s) {
      final ink = s.color;
      return ink != null && theme.inkOnFill.inkOn(ink, fill) != ink;
    }

    var covered = 0;
    for (final r in runs) {
      covered += r.end - r.start;
      if (changes(of(r.style))) return true;
    }
    return covered < length && changes(plain);
  }

  /// Builds the paragraph of [text] with [runs], laid out at [width]
  /// (unwrapped at 1e7, B.2.4), with the forced strut and the theme's
  /// locale on the paragraph and every run. With [fill], each run's ink
  /// is `inkOn(ink, fill)` and the runs and their edges are the plain
  /// paragraph's (B.3.3). A [lead] above 0 starts the first row that far
  /// in, behind an empty placeholder of [leadUnits] before [text]: a long
  /// line's chunk going on along the row its previous chunk ends on
  /// (B.2.4). Counts the units shaped and any style without a locale.
  ui.Paragraph build(
    String text,
    List<StyleRun> runs, {
    double? width,
    Color? fill,
    double lead = 0,
  }) {
    final paragraphStyle = plain.getParagraphStyle(
      textDirection: TextDirection.ltr,
      strutStyle: metrics.strut,
      locale: CodeTextTheme.locale,
    );
    final builder = ui.ParagraphBuilder(paragraphStyle)
      ..pushStyle(_ui(plain, fill));
    if (lead > 0) builder.addPlaceholder(lead, 0, ui.PlaceholderAlignment.top);
    var at = 0;
    for (final r in runs) {
      if (r.start > at) builder.addText(text.substring(at, r.start));
      builder
        ..pushStyle(_ui(of(r.style), fill))
        ..addText(text.substring(r.start, r.end))
        ..pop();
      at = r.end;
    }
    if (at < text.length) builder.addText(text.substring(at));
    CodeTextStats.unitsShaped += text.length;
    return builder.build()
      ..layout(ui.ParagraphConstraints(width: width ?? 1e7));
  }

  ui.TextStyle _ui(TextStyle style, Color? fill) {
    if (style.locale == null) CodeTextStats.localesMissing++;
    final ink = style.color;
    if (fill == null || ink == null) return style.getTextStyle();
    return style
        .copyWith(color: theme.inkOnFill.inkOn(ink, fill))
        .getTextStyle();
  }
}
