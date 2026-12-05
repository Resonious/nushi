import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:sumi/src/display/line_display.dart';
import 'package:sumi/src/layout/code_paragraph.dart';
import 'package:sumi/src/layout/layout_cache.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/unicode/clusters.dart';

/// Finds, or builds, an entry's ink paragraph for a fill; null draws the
/// plain one.
typedef InkLookup = ui.Paragraph? Function(
  LaidLine line,
  CacheEntry entry,
  ui.Color fill,
);

/// A line, or a long line's chunk, as its cache entry holds it laid out
/// (B.2.5): its display, rows and width, and its geometry in model
/// columns. Columns are UTF-16 offsets in the whole line's model text;
/// coordinates are in the piece's own box, x from its left edge and y
/// from its first row's top. Geometry comes from the plain paragraph,
/// columns through the entry's display map. Rows are whole multiples of
/// `lh` (forced strut, B.2.3), so a box's row is its middle's `y ~/ lh`.
/// A chunk with a lead has a placeholder before its text in the
/// paragraph; display offsets are shifted past it on the way in and back
/// on the way out. Internal.
final class LaidLine {
  /// An entry as piece [chunk] of [line], starting at the line's column
  /// [start].
  new(
    this._entry, {
    required this.line,
    required this.chunk,
    required this.start,
    required double lineHeight,
    required double caretWidth,
    required this._ink,
  }) : _lh = lineHeight,
       _caret = caretWidth;

  final CacheEntry _entry;
  final double _lh;
  final double _caret;
  final InkLookup _ink;

  /// The line.
  final int line;

  /// The chunk; 0 for a line that is not long.
  final int chunk;

  /// The line's column where this piece starts.
  final int start;

  /// The piece's length in model units.
  int get length => _entry.key.text.length;

  /// The piece's display text and column map.
  LineDisplay get display => _entry.display;

  /// Rows it takes (1 when unwrapped).
  int get rows => _entry.rows;

  /// Its widest row in pixels.
  double get widthPx => _entry.widthPx;

  /// The x its first row starts at: a wrapped long line's chunk goes on
  /// along the row its previous chunk ends on (B.2.4); 0 otherwise.
  double get lead => _entry.key.lead;

  /// The x its last row's text ends at, trailing spaces included: where
  /// the next chunk of a wrapped long line goes on.
  double get endX => _entry.endX ??= _end();

  double _end() {
    final shown = _shown;
    if (shown.isEmpty) return lead;
    final last = previousClusterBoundary(shown, shown.length - 1);
    final boxes = _plain.getBoxesForRange(_pre + last, _pre + shown.length);
    final metrics = _plain.computeLineMetrics();
    var x = metrics.isEmpty ? 0.0 : metrics.last.left + metrics.last.width;
    for (final b in boxes) {
      x = math.max(x, b.right);
    }
    return x;
  }

  ui.Paragraph get _plain => _entry.plain;

  /// Paragraph units before the display text: the lead's placeholder.
  int get _pre => leadUnits(lead);

  String get _shown => _entry.display.text;

  /// [column] of the whole line as a display offset in this piece.
  int _toDisplay(int column) =>
      display.toDisplay((column - start).clamp(0, length));

  int _rowOf(ui.TextBox box) =>
      ((box.top + box.bottom) / 2 / _lh).floor().clamp(0, rows - 1);

  /// The left (or, with [right], the right) edge of display units [from]
  /// to [to], and its row; null when the paragraph gives no box.
  ({double x, int row})? _edge(int from, int to, {required bool right}) {
    final boxes = _plain.getBoxesForRange(_pre + from, _pre + to);
    if (boxes.isEmpty) return null;
    final box = right ? boxes.last : boxes.first;
    return (x: right ? box.right : box.left, row: _rowOf(box));
  }

  ({double x, int row}) _caretAt(int d, CaretBias bias) {
    final shown = _shown;
    if (shown.isEmpty) return (x: lead, row: 0);
    final after = d < shown.length
        ? _edge(d, nextClusterBoundary(shown, d + 1), right: false)
        : null;
    final before = d > 0
        ? _edge(previousClusterBoundary(shown, d - 1), d, right: true)
        : null;
    final pick = bias == CaretBias.upstream ? before ?? after : after ?? before;
    return pick ?? (x: lead, row: 0);
  }

  /// Boxes of columns [from] to [to], each one row high (B.6.1), in order.
  List<ui.Rect> boxesFor(int from, int to) {
    final a = _toDisplay(from);
    final b = _toDisplay(to);
    final boxes = b > a
        ? _plain.getBoxesForRange(_pre + a, _pre + b)
        : const <ui.TextBox>[];
    if (boxes.isEmpty) {
      final c = caretRect(from, CaretBias.downstream);
      return [ui.Rect.fromLTWH(c.left, c.top, 0, _lh)];
    }
    // One box per row: the paragraph gives one per run.
    final spans = <int, (double, double)>{};
    for (final box in boxes) {
      final row = _rowOf(box);
      final had = spans[row];
      spans[row] = had == null
          ? (box.left, box.right)
          : (math.min(had.$1, box.left), math.max(had.$2, box.right));
    }
    final rowsOf = spans.keys.toList()..sort();
    return [
      for (final row in rowsOf)
        ui.Rect.fromLTRB(
          spans[row]!.$1,
          row * _lh,
          spans[row]!.$2,
          (row + 1) * _lh,
        ),
    ];
  }

  /// The column nearest [local] (a full-width glyph's left half before
  /// it, its right half after) and the caret bias for a row end.
  ({int column, CaretBias bias}) offsetAt(ui.Offset local) {
    final row = (local.dy / _lh).floor().clamp(0, rows - 1);
    final shown = _shown;
    final hit = _plain.getPositionForOffset(
      ui.Offset(local.dx, (row + 0.5) * _lh),
    );
    final d = previousClusterBoundary(
      shown,
      (hit.offset - _pre).clamp(0, shown.length),
    );
    // At a soft wrap the end of this row is the start of the next one:
    // upstream keeps the caret on this row.
    final atRowEnd =
        row < rows - 1 && _caretAt(d, CaretBias.downstream).row > row;
    // Inside a tab's spaces, the nearer side of the tab.
    final before = display.toModel(d);
    final after = display.toModel(d, roundUp: true);
    var model = before;
    if (after != before) {
      final from = display.toDisplay(before);
      final to = display.toDisplay(after);
      if (2 * (d - from) > to - from) model = after;
    }
    return (
      column: start + model,
      bias: atRowEnd ? CaretBias.upstream : CaretBias.downstream,
    );
  }

  /// The caret at [column], one row high; at a wrap edge [bias] picks the
  /// row (B.6.2).
  ui.Rect caretRect(int column, CaretBias bias) {
    final at = _caretAt(_toDisplay(column), bias);
    return ui.Rect.fromLTWH(at.x, at.row * _lh, _caret, _lh);
  }

  /// Draws the plain paragraph with its top left at [origin].
  void paint(ui.Canvas canvas, ui.Offset origin) =>
      canvas.drawParagraph(_plain, origin);

  /// Draws the ink paragraph for [fill] (B.3.3): the plain paragraph's
  /// runs with `inkOn` colours, or the plain one when no run's ink changes
  /// on that fill.
  void paintInk(ui.Canvas canvas, ui.Offset origin, ui.Color fill) =>
      canvas.drawParagraph(_ink(this, _entry, fill) ?? _plain, origin);
}
