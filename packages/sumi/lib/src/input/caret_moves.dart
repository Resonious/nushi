import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:sumi/src/input/fold_moves.dart';
import 'package:sumi/src/input/text_rows.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/src/state/commands.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';

/// The read-only command table of B.9.3, by AppKit selector name (with or
/// without its colon): caret moves and extends, page moves and the
/// scroll-only keys. Horizontal, word, line and document moves are the
/// core's (A.13.1); rows, pages and the goal x are this part's (B.6.2).
/// After a move the view follows the caret with the least scroll, a row
/// to spare. A fold is one unit (B.8.4, B-D10): a move whose end would
/// land on a hidden line goes on past the fold, or back to its header's
/// end, so these moves never open a fold; only the document moves land
/// where they land and open what holds it.
final class CaretMoves {
  /// Moves on [model] in [box]; [box] null (not laid out yet) leaves the
  /// row moves out.
  new(this.model, this.box);

  /// The model.
  final CodeModel model;

  /// The render box, when laid out.
  final RenderCodeText? box;

  /// Runs [selector]; false when it is not a read-only command.
  bool run(String selector) {
    final name = selector.endsWith(':')
        ? selector.substring(0, selector.length - 1)
        : selector;
    const modify = 'AndModifySelection';
    final extend = name.endsWith(modify);
    final base = extend ? name.substring(0, name.length - modify.length) : name;
    switch (base) {
      case 'moveLeft' || 'moveBackward':
        _core(Unit.grapheme, forward: false, extend: extend);
      case 'moveRight' || 'moveForward':
        _core(Unit.grapheme, forward: true, extend: extend);
      case 'moveWordLeft' || 'moveWordBackward':
        _core(Unit.word, forward: false, extend: extend);
      case 'moveWordRight' || 'moveWordForward':
        _core(Unit.word, forward: true, extend: extend);
      case 'moveToBeginningOfParagraph':
        _core(Unit.line, forward: false, extend: extend);
      case 'moveToEndOfParagraph':
        _core(Unit.line, forward: true, extend: extend);
      case 'moveToBeginningOfDocument':
        _core(Unit.document, forward: false, extend: extend);
      case 'moveToEndOfDocument':
        _core(Unit.document, forward: true, extend: extend);
      case 'moveParagraphBackward':
        _paragraph(forward: false, extend: extend);
      case 'moveParagraphForward':
        _paragraph(forward: true, extend: extend);
      case 'moveUp':
        _rows(-1, extend: extend);
      case 'moveDown':
        _rows(1, extend: extend);
      case 'pageUp':
        _rows(-_page, extend: extend, scroll: true);
      case 'pageDown':
        _rows(_page, extend: extend, scroll: true);
      case 'moveToLeftEndOfLine':
        _rowEdge(end: false, extend: extend);
      case 'moveToRightEndOfLine':
        _rowEdge(end: true, extend: extend);
      case 'scrollPageUp' when !extend:
        _scrollBy(-_page * _lh);
      case 'scrollPageDown' when !extend:
        _scrollBy(_page * _lh);
      case 'scrollToBeginningOfDocument' when !extend:
        _scrollTo(0);
      case 'scrollToEndOfDocument' when !extend:
        _scrollTo(double.infinity);
      case 'centerSelectionInVisibleArea' when !extend:
        _center();
      case 'selectAll' when !extend:
        model.run(selectAll);
      default:
        return false;
    }
    return true;
  }

  SelectionRange get _range => model.selection.primary;

  double get _lh => box?.geometry?.lineHeight ?? 1;

  /// A page: the rows in view less one kept for context.
  int get _page => math.max(1, (box?.geometry?.viewportRows ?? 2) - 1);

  void _core(Unit unit, {required bool forward, required bool extend}) {
    moveOverFolds(model, unit, forward: forward, extend: extend);
    follow();
  }

  /// AppKit's paragraph extend: to the line's edge, or past the break to
  /// the next line's edge when already there.
  void _paragraph({required bool forward, required bool extend}) {
    final doc = model.doc;
    final head = _range.head;
    final from = forward
        ? math.min(doc.length, head + 1)
        : math.max(0, head - 1);
    final line = doc.lineAt(from);
    // A fold is one paragraph (B.8.4): a hidden line gives its block's
    // edge, where the plain move lands.
    final block = model.folds.hiding(line);
    final int to;
    if (block == null) {
      to = forward ? doc.lineEnd(line) : doc.lineStart(line);
    } else if (!forward) {
      to = doc.lineStart(block.header);
    } else if (block.lastHidden + 1 < doc.lineCount) {
      to = doc.lineEnd(block.lastHidden + 1);
    } else {
      to = doc.lineEnd(block.header);
    }
    _set(extend ? SelectionRange(_range.anchor, to) : SelectionRange.caret(to));
  }

  void _rows(int by, {required bool extend, bool scroll = false}) {
    final box = this.box;
    if (box == null || box.geometry == null) return;
    final rows = TextRows(box);
    try {
      final r = _range;
      final from = extend || r.isEmpty ? r.head : (by < 0 ? r.start : r.end);
      final bias = from == r.head ? r.bias : CaretBias.downstream;
      final caret = rows.caretOf(from, bias);
      final goal = r.goalX ?? caret.x;
      final index = model.rows;
      var target = index.rowOfLine(caret.line) + caret.row + by;
      // A folded header's chip row is no text row: a move down goes on
      // to the row below it, a move up takes the header's last row.
      if (by > 0 &&
          target < index.totalRows &&
          _isChipRow(index.lineAtRow(target), rows)) {
        target++;
      }
      CaretAt to;
      if (target < 0) {
        to = (offset: 0, bias: CaretBias.downstream);
      } else if (target >= index.totalRows) {
        to = (offset: model.doc.length, bias: CaretBias.downstream);
      } else {
        final at = index.lineAtRow(target);
        final row = math.min(at.rowInLine, rows.rowsOf(at.line) - 1);
        to = rows.at(at.line, row, goal);
      }
      final shown = outOfFolds(model, to.offset, forward: false);
      if (shown != to.offset) to = (offset: shown, bias: to.bias);
      final anchor = extend ? r.anchor : to.offset;
      _set(
        SelectionRange(anchor, to.offset, goalX: goal, bias: to.bias),
        follow: false,
      );
      if (scroll) _scrollBy(by * _lh);
      follow(rows);
    } finally {
      rows.dispose();
    }
  }

  /// Whether [at] is a folded header's chip row (B.8.2): past its text
  /// rows.
  static bool _isChipRow(({int line, int rowInLine}) at, TextRows rows) =>
      at.rowInLine > 0 && at.rowInLine >= rows.rowsOf(at.line);

  void _rowEdge({required bool end, required bool extend}) {
    final box = this.box;
    if (box == null || box.geometry == null) {
      _core(Unit.line, forward: end, extend: extend);
      return;
    }
    final rows = TextRows(box);
    try {
      final r = _range;
      final from = extend || r.isEmpty ? r.head : (end ? r.end : r.start);
      final bias = from == r.head ? r.bias : CaretBias.downstream;
      final caret = rows.caretOf(from, bias);
      final to = end
          ? rows.rowEnd(caret.line, caret.row)
          : rows.rowStart(caret.line, caret.row);
      final anchor = extend ? r.anchor : to.offset;
      _set(SelectionRange(anchor, to.offset, bias: to.bias), follow: false);
      follow(rows);
    } finally {
      rows.dispose();
    }
  }

  void _set(SelectionRange range, {bool follow = true}) {
    model.dispatch(
      model.state.update(
        selection: CodeSelection.single(range),
        event: EditEvent.select,
        scrollIntoView: true,
      ),
    );
    if (follow) this.follow();
  }

  ScrollPosition? get _vertical => switch (box?.vertical) {
    final ScrollPosition p when p.hasContentDimensions => p,
    _ => null,
  };

  void _scrollTo(double pixels) {
    final v = _vertical;
    if (v == null) return;
    final to = pixels.clamp(v.minScrollExtent, v.maxScrollExtent);
    if (to != v.pixels) v.jumpTo(to);
  }

  void _scrollBy(double delta) {
    final v = _vertical;
    if (v != null) _scrollTo(v.pixels + delta);
  }

  /// The caret's row top in content pixels and its x from column 0.
  ({double top, double x})? _caretPlace(TextRows rows) {
    final g = box?.geometry;
    if (g == null) return null;
    final r = _range;
    final caret = rows.caretOf(r.head, r.bias);
    final row = model.rows.rowOfLine(caret.line) + caret.row;
    return (top: g.padding.top + row * g.lineHeight, x: caret.x);
  }

  /// Scrolls the least that brings the caret's row inside the viewport
  /// with a row to spare (B.5.3) and, unwrapped, its x inside the text
  /// area with two columns to spare.
  void follow([TextRows? laid]) {
    final box = this.box;
    final g = box?.geometry;
    final v = _vertical;
    if (box == null || g == null || v == null) return;
    final rows = laid ?? TextRows(box);
    try {
      final at = _caretPlace(rows);
      if (at == null) return;
      final lh = g.lineHeight;
      final height = g.size.height;
      final pixels = v.pixels;
      if (at.top - pixels < lh) {
        _scrollTo(at.top - lh);
      } else if (at.top + 2 * lh - pixels > height) {
        _scrollTo(at.top + 2 * lh - height);
      }
      final h = box.horizontal;
      if (box.wrap || h is! ScrollPosition || !h.hasContentDimensions) return;
      final spare = 2 * (box.metrics?.narrowAdvance ?? 0);
      final width = g.textWidth;
      var x = h.pixels;
      if (at.x - spare < x) {
        x = at.x - spare;
      } else if (at.x + spare > x + width) {
        x = at.x + spare - width;
      }
      x = x.clamp(h.minScrollExtent, h.maxScrollExtent);
      if (x != h.pixels) h.jumpTo(x);
    } finally {
      if (laid == null) rows.dispose();
    }
  }

  /// ⌃L: the caret's row at the middle of the viewport.
  void _center() {
    final box = this.box;
    final g = box?.geometry;
    if (box == null || g == null) return;
    final rows = TextRows(box);
    try {
      final at = _caretPlace(rows);
      if (at != null) _scrollTo(at.top - 0.5 * g.size.height);
    } finally {
      rows.dispose();
    }
  }
}
