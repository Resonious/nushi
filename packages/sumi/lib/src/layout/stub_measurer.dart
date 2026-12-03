import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:sumi/src/display/line_display.dart';
import 'package:sumi/src/layout/code_metrics.dart';
import 'package:sumi/src/layout/layout_cache.dart';
import 'package:sumi/src/layout/line_measurer.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/unicode/clusters.dart';
import 'package:sumi/src/unicode/width.dart';
import 'package:sumi/src/widget/theme.dart';

/// A [LineMeasurer] that measures by cells and builds no paragraph: a
/// narrow cell is `narrowAdvance` wide, a wide one `wideAdvance / 2`, and
/// a wrapped line breaks at the text width wherever it falls. It paints
/// nothing. The S2 lanes build rows, scrolling, gestures and painters
/// against it until `LineLayout` lands (C.7.2); tests that need real
/// glyph geometry use `LineLayout`.
final class StubMeasurer implements LineMeasurer {
  /// A measurer of `model`'s current document.
  new(this._model);

  final CodeModel _model;
  CodeMetrics? _metrics;
  double _caretWidth = 1.5;
  int _tabSize = 4;

  @override
  void configure({
    required CodeTextTheme theme,
    required CodeMetrics metrics,
    required int tabSize,
  }) {
    _metrics = metrics;
    _caretWidth = theme.caretWidth;
    _tabSize = tabSize;
  }

  @override
  MeasuredLine layout(int line, {int chunk = 0, double? width}) {
    final metrics = _metrics;
    if (metrics == null) throw StateError('layout before configure');
    final doc = _model.doc;
    var start = 0;
    String text;
    if (doc.isLongLine(line)) {
      final chunks = doc.lineChunks(line);
      for (var i = 0; i < chunk; i++) {
        start += chunks[i].length;
      }
      text = chunks[chunk];
    } else {
      text = doc.lineText(line);
    }
    final display = LineDisplay.of(text, tabSize: _tabSize);
    return _CellLine(
      line: line,
      chunk: chunk,
      start: start,
      length: text.length,
      display: display,
      wrapWidth: width,
      lineHeight: metrics.lineHeight.toDouble(),
      caretWidth: _caretWidth,
      px: _prefix(display.text, metrics),
    );
  }

  /// Pixels before each display unit (a unit inside a cluster takes its
  /// cluster's start), and the total at the end.
  static Float64List _prefix(String shown, CodeMetrics m) {
    final px = Float64List(shown.length + 1);
    var x = 0.0;
    var i = 0;
    while (i < shown.length) {
      final next = nextClusterBoundary(shown, i + 1);
      final cells = clusterCells(shown, i, next);
      for (var j = i; j < next; j++) {
        px[j] = x;
      }
      x += cells == 2 ? m.wideAdvance : cells * m.narrowAdvance;
      i = next;
    }
    px[shown.length] = x;
    return px;
  }

  @override
  void update(CodeUpdate update) {}

  @override
  void spansChanged(List<int> lines) {}

  @override
  void dispose() {}

  @override
  LayoutCache? get debugCache => null;
}

final class _CellLine implements MeasuredLine {
  new({
    required this.line,
    required this.chunk,
    required this.start,
    required this.length,
    required this.display,
    required double? wrapWidth,
    required double lineHeight,
    required double caretWidth,
    required this._px,
  }) : _wrap = wrapWidth == null || wrapWidth <= 0 ? null : wrapWidth,
       _lh = lineHeight,
       _caret = caretWidth;

  @override
  final int line;
  @override
  final int chunk;
  @override
  final int start;
  @override
  final int length;
  @override
  final LineDisplay display;

  final double? _wrap;
  final double _lh;
  final double _caret;
  final Float64List _px;

  double get _total => _px[_px.length - 1];

  @override
  double get lead => 0;

  @override
  double get endX {
    final w = _wrap;
    return w == null ? _total : _total - (rows - 1) * w;
  }

  @override
  int get rows {
    final w = _wrap;
    return w == null ? 1 : math.max(1, (_total / w).ceil());
  }

  @override
  double get widthPx => _wrap == null ? _total : math.min(_total, _wrap);

  double _pxAt(int column) {
    final d = display.toDisplay((column - start).clamp(0, length));
    return _px[d.clamp(0, _px.length - 1)];
  }

  ({int row, double x}) _place(double p, CaretBias bias) {
    final w = _wrap;
    if (w == null) return (row: 0, x: p);
    var row = math.min((p / w).floor(), rows - 1);
    if (bias == CaretBias.upstream && row > 0 && p == row * w) row--;
    return (row: row, x: p - row * w);
  }

  @override
  List<Rect> boxesFor(int from, int to) {
    final a = _pxAt(from);
    final b = _pxAt(to);
    final w = _wrap;
    if (w == null) return [Rect.fromLTRB(a, 0, b, _lh)];
    final first = _place(a, CaretBias.downstream);
    final last = _place(b, CaretBias.upstream);
    return [
      for (var r = first.row; r <= last.row; r++)
        Rect.fromLTRB(
          r == first.row ? first.x : 0,
          r * _lh,
          r == last.row ? last.x : w,
          (r + 1) * _lh,
        ),
    ];
  }

  @override
  ({int column, CaretBias bias}) offsetAt(Offset local) {
    final w = _wrap;
    final row = (local.dy / _lh).floor().clamp(0, rows - 1);
    final rowStart = w == null ? 0.0 : row * w;
    final rowEnd = w == null ? _total : math.min(_total, (row + 1) * w);
    final target = (rowStart + local.dx).clamp(rowStart, rowEnd);
    var best = 0;
    var bestGap = double.infinity;
    final shown = display.text;
    var d = 0;
    while (true) {
      final p = _px[d];
      if (p >= rowStart && p <= rowEnd) {
        final gap = (p - target).abs();
        if (gap < bestGap) {
          best = d;
          bestGap = gap;
        }
      }
      if (d >= shown.length) break;
      d = nextClusterBoundary(shown, d + 1);
    }
    final atRowEnd = w != null && row < rows - 1 && _px[best] == rowEnd;
    return (
      column: start + display.toModel(best, roundUp: _px[best] > target),
      bias: atRowEnd ? CaretBias.upstream : CaretBias.downstream,
    );
  }

  @override
  Rect caretRect(int column, CaretBias bias) {
    final at = _place(_pxAt(column), bias);
    return Rect.fromLTWH(at.x, at.row * _lh, _caret, _lh);
  }

  @override
  void paint(Canvas canvas, Offset origin) {}

  @override
  void paintInk(Canvas canvas, Offset origin, Color fill) {}
}
