// Layout counts its work in CodeTextStats, marked for tests so hosts
// never read it (B.15).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:sumi/src/display/line_display.dart';
import 'package:sumi/src/highlight/span_lookup.dart';
import 'package:sumi/src/layout/code_metrics.dart';
import 'package:sumi/src/layout/code_paragraph.dart';
import 'package:sumi/src/layout/laid_line.dart';
import 'package:sumi/src/layout/layout_cache.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/widget/stats.dart';
import 'package:sumi/src/widget/theme.dart';

/// The render box's one way to lay out text (B.2, B.3.1): `performLayout`
/// asks it for each line, or long-line chunk, in view and never builds a
/// paragraph itself. Each line, or each chunk of a long line, is one
/// paragraph of its display text (tabs expanded, specials shown as
/// U+00A0, A.6) with spans sliced to it, the forced strut and the theme's
/// locale, kept in a [LayoutCache] by (line, chunk) and checked against
/// its text's identity, span version, tab size, width, theme, font size,
/// start cells and, for a wrapped long line's chunk, its lead. Each box
/// owns one, with its own cache, and disposes it. Internal.
final class LineLayout {
  /// A measurer of `model`'s current document, drawing `spans`.
  new(this._model, this._spans);

  final CodeModel _model;
  final SpanLookup _spans;
  final LayoutCache _cache = LayoutCache();
  CodeStyles? _styles;
  int _tabSize = 4;

  /// What later layouts draw with; a change of any part makes lookups at
  /// the old values rebuild (B.2.7's key).
  void configure({
    required CodeTextTheme theme,
    required CodeMetrics metrics,
    required int tabSize,
  }) {
    final styles = _styles;
    if (styles == null || styles.theme != theme || styles.metrics != metrics) {
      _styles = CodeStyles(theme, metrics);
    }
    _tabSize = tabSize;
    _cache.nextFrame();
  }

  /// [line]'s piece [chunk] (0 for a line that is not long) laid out at
  /// [width], or unwrapped when [width] is null, from the model's current
  /// document. A hit in the cache builds nothing.
  LaidLine layout(int line, {int chunk = 0, double? width}) {
    final styles = _styles;
    if (styles == null) throw StateError('layout before configure');
    final doc = _model.doc;
    var start = 0;
    var startCells = 0;
    var lead = 0.0;
    String text;
    if (doc.isLongLine(line)) {
      text = doc.lineChunks(line)[chunk];
      start = doc.chunkStart(line, chunk);
      final long = _model.rows.longLine(line);
      startCells = long?.startCellsOf(chunk) ?? 0;
      if (width != null) lead = long?.leadOf(chunk) ?? 0;
    } else {
      RangeError.checkValueInInterval(chunk, 0, 0, 'chunk');
      text = doc.lineText(line);
    }
    final key = CacheKey(
      text: text,
      spanVersion: _spans.spanVersion(line),
      tabSize: _tabSize,
      width: width,
      theme: styles.theme,
      fontSize: styles.metrics.fontSize,
      startCells: startCells,
      lead: lead,
    );
    var entry = _cache.entryFor(line, chunk, key);
    if (entry == null) {
      entry = _build(styles, key, line, chunk);
      _cache.put(line, chunk, entry);
    }
    return LaidLine(
      entry,
      line: line,
      chunk: chunk,
      start: start,
      lineHeight: styles.metrics.lineHeight.toDouble(),
      caretWidth: CodeTextTheme.caretWidth,
      ink: _inkFor,
    );
  }

  CacheEntry _build(CodeStyles styles, CacheKey key, int line, int chunk) {
    final display = LineDisplay.of(
      key.text,
      tabSize: key.tabSize,
      startCells: key.startCells,
    );
    final runs = styleRuns(
      display,
      _spans.spansAt(line, chunk),
      key.text.length,
    );
    final paragraph = styles.build(
      display.text,
      runs,
      width: key.width,
      lead: key.lead,
    );
    CodeTextStats.linesShaped++;
    CodeTextStats.paragraphsBuilt++;
    final lh = styles.metrics.lineHeight;
    return CacheEntry(
      key: key,
      display: display,
      plain: paragraph,
      rows: math.max(1, (paragraph.height / lh).round()),
      widthPx: key.width == null
          ? paragraph.maxIntrinsicWidth
          : paragraph.longestLine,
    );
  }

  /// [entry]'s ink paragraph for [fill] (B.3.3), built the first time the
  /// entry meets that fill; null when no run's ink changes on it, or when
  /// the entry is no longer current (its plain paragraph is drawn).
  ui.Paragraph? _inkFor(LaidLine line, CacheEntry entry, ui.Color fill) {
    final slot = fill.toARGB32();
    if (entry.ink.containsKey(slot)) return entry.ink[slot];
    final styles = _styles;
    if (styles == null ||
        entry.key.spanVersion != _spans.spanVersion(line.line)) {
      return null;
    }
    // A translucent fill reads over the background (B.3.3).
    final opaque = fill.a >= 1
        ? fill
        : ui.Color.alphaBlend(fill, styles.theme.background);
    final runs = styleRuns(
      entry.display,
      _spans.spansAt(line.line, line.chunk),
      entry.key.text.length,
    );
    ui.Paragraph? ink;
    if (styles.inkChanges(runs, entry.display.text.length, opaque)) {
      ink = styles.build(
        entry.display.text,
        runs,
        width: entry.key.width,
        fill: opaque,
        lead: entry.key.lead,
      );
      CodeTextStats.inkParagraphsBuilt++;
    }
    if (!_cache.setInk(line.line, line.chunk, entry, slot, ink)) {
      ink?.dispose();
      return null;
    }
    return ink;
  }

  /// A transaction landed: the cache is re-keyed in one pass (changed
  /// lines dropped, lines below shifted), counted in
  /// `CodeTextStats.cacheRekeys`.
  void update(CodeUpdate update) => _cache.rekey(update.splices);

  /// The spans of [lines] changed: their entries rebuild on next lookup.
  void spansChanged(List<int> lines) => lines.forEach(_cache.drop);

  /// Drops every entry, disposing every paragraph (on detach).
  void dispose() => _cache.dispose();

  /// Tests: the paragraph cache behind it.
  @visibleForTesting
  LayoutCache get debugCache => _cache;
}
