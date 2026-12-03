import 'package:flutter/rendering.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/scroll/anchors.dart';
import 'package:sumi/src/render/scroll/place_state.dart';
import 'package:sumi/src/render/scroll/row_walk.dart';
import 'package:sumi/src/render/scroll/view_rects.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/text/pos.dart';
import 'package:sumi/src/widget/code_place.dart';

/// The controller's place in its view (B.5, B.12.2): the last known top
/// line, the jump or reveal the next layout lands, and the rows of the
/// last layout for geometry questions. It outlives the render box: while
/// detached, `reveal` and `goTo` record a pending anchor applied at the
/// next attach, and `place` is the last known one. Internal.
///
/// Between layouts it keeps the anchor the next layout holds still (the
/// caret's row when it was in view and the view focused, else the top
/// row) and, unwrapped, the long-line chunk under the text area's left
/// edge; both follow the document's changes and the user's scrolling.
/// A transaction that asks to reveal the caret (every command's) makes
/// the next layout scroll the least that shows it.
final class ViewPlace {
  /// A place that opens at [initial], if given.
  new({CodePlace? initial}) : _place = initial ?? const CodePlace();

  CodePlace _place;
  RenderBox? _box;
  RowsInView _rows = RowsInView.empty;
  FrameGeometry? _geometry;
  final PlaceState _state = PlaceState();

  /// The box attached, if any.
  RenderBox? get box => _box;

  /// The place: the top line of the last layout (or the one asked for,
  /// before any) and [model]'s caret.
  CodePlace place(CodeModel model) {
    _state.bind(model, _mapTop);
    final head = model.selection.primary.head;
    final pos = model.doc.posAt(head);
    return CodePlace(
      topLine: _place.topLine,
      line: pos.line,
      column: pos.column,
    );
  }

  /// Puts the caret at [place]'s line and column and its top line at the
  /// top of the view in the next layout (B-SCROLL-11).
  void restore(CodeModel model, CodePlace place) {
    _state.bind(model, _mapTop);
    final doc = model.doc;
    final top = place.topLine.clamp(0, doc.lineCount - 1);
    _place = CodePlace(topLine: top, line: place.line, column: place.column);
    final line = place.line.clamp(0, doc.lineCount - 1);
    final at = doc.offsetAt(CodePos(line, place.column));
    model.dispatch(model.state.update(selection: CodeSelection.caret(at)));
    _state.pending = TopLineRequest(top);
    _box?.markNeedsLayout();
  }

  /// B.5.3's reveal of [range]: open folds, select when [select], and
  /// land its first row [at] down the viewport in the next layout unless
  /// it is in view clear of [clearOf].
  Revealed reveal(
    CodeModel model,
    CodeRange range, {
    double at = 0.3,
    Rect? clearOf,
    bool select = false,
  }) {
    _state.bind(model, _mapTop);
    final doc = model.doc;
    final start = doc.posAt(range.start.clamp(0, doc.length));
    final end = doc.posAt(range.end.clamp(0, doc.length));
    if (select) {
      model.dispatch(
        model.state.update(
          selection: CodeSelection.single(
            SelectionRange(range.start, range.end),
          ),
        ),
      );
    } else {
      openFoldsAt(model, start.line);
      openFoldsAt(model, end.line);
    }
    final g = _geometry;
    final rects = _box == null || g == null
        ? null
        : rangeRows(_rows, g, start, end);
    if (rects != null && g != null && shownClear(rects, g, clearOf)) {
      return Revealed.shown;
    }
    _state.pending = RevealRequest(start.line, start.column, at);
    _box?.markNeedsLayout();
    if (_box == null || g == null || clearOf == null) return Revealed.shown;
    final room = needsRoom(model, g, rects, start.line, at, clearOf);
    return room ? Revealed.needsRoom : Revealed.shown;
  }

  /// B.5.2's jump: the caret at [line], [column], revealed at 0.3 when out
  /// of view.
  void goTo(CodeModel model, int line, {int column = 0}) {
    _state.bind(model, _mapTop);
    final doc = model.doc;
    final l = line.clamp(0, doc.lineCount - 1);
    final c = column.clamp(0, doc.lineLength(l));
    model.dispatch(
      model.state.update(
        selection: CodeSelection.caret(doc.offsetAt(CodePos(l, c))),
      ),
    );
    final g = _geometry;
    final caret = _box == null || g == null
        ? null
        : caretInRows(_rows, g, l, c);
    if (caret == null || g == null || !insideView(caret, g)) {
      _state.pending = RevealRequest(l, c, 0.3);
    }
    _box?.markNeedsLayout();
  }

  /// The next layout keeps [line]'s first row in view where the last
  /// layout put it, whatever the anchor rule picks (B.8.4: a chevron or
  /// chip press keeps the header's screen y and moves the content below);
  /// nothing when its first row is not in the viewport, where the anchor
  /// rule keeps what is in view still (B.5.1).
  void holdRow(int line) {
    final g = _geometry;
    if (_box == null || g == null) return;
    for (final p in _rows.pieces) {
      if (p.line != line) continue;
      if (p.top < 0 || p.top >= g.size.height) return;
      _state.pending = HoldRequest(
        KeptAnchor(
          line: line,
          column: p.layout.start,
          dy: p.top,
          span: p.rows * g.lineHeight,
          at: g.scrollY,
        ),
      );
      _box?.markNeedsLayout();
      return;
    }
  }

  /// The rows of lines [first] to [last] in view, in global coordinates;
  /// null when none is in view or no box is attached.
  Rect? globalRectOfLines(int first, int last) {
    final box = _box;
    final g = _geometry;
    if (box == null || g == null || !box.attached) return null;
    final local = linesRect(_rows, g, first, last);
    if (local == null) return null;
    return Rect.fromPoints(
      box.localToGlobal(local.topLeft),
      box.localToGlobal(local.bottomRight),
    );
  }

  /// The anchor a layout takes when a jump, reveal or restore is pending;
  /// null otherwise. Called by the row walk (lane (b)).
  ScrollAnchor? takePending(LayoutInputs inputs) {
    _state
      ..bind(inputs.model, _mapTop)
      ..focused = inputs.focused
      ..wrap = inputs.wrap;
    final request = _state.pending;
    _state.pending = null;
    final g = inputs.geometry;
    switch (request) {
      case null:
        return null;
      case TopLineRequest(:final line):
        return anchorAt(inputs, line, 0, dy: g.padding.top);
      case HoldRequest(:final kept):
        return anchorAt(inputs, kept.line, kept.column, dy: kept.dy);
      case RevealRequest(:final line, :final column, :final at):
        if (!inputs.wrap) _state.sideReveal = (line: line, column: column);
        final dy = (at * g.size.height).roundToDouble();
        return anchorAt(inputs, line, column, dy: dy);
      case CaretRequest():
        final model = inputs.model;
        final pos = model.doc.posAt(model.selection.primary.head);
        if (!inputs.wrap) {
          _state.sideReveal = (line: pos.line, column: pos.column);
        }
        return caretAnchor(inputs, pos.line, pos.column);
    }
  }

  /// The anchor the last layout kept, moved by the scroll since; null
  /// when there is none, when it was kept at the top (a view at its top
  /// stays there, so a `padding.top` change shows above line 0), or when
  /// the scroll took it out of the rows a layout lays out.
  ScrollAnchor? carried(LayoutInputs inputs) {
    final kept = _state.kept;
    if (kept == null || kept.at <= 0) return null;
    final g = inputs.geometry;
    final dy = kept.dy - (g.scrollY - kept.at);
    final band = overscanRows * g.lineHeight;
    if (dy > g.size.height + band || dy + kept.span < -band) return null;
    return anchorAt(inputs, kept.line, kept.column, dy: dy);
  }

  /// A layout clamped an offset [by] pixels (vertically when [vertical]):
  /// the anchors kept keep their place in the box.
  void clamped(double by, {required bool vertical}) =>
      _state.shiftKept(by, vertical: vertical);

  /// The horizontal reveal of the pending jump or reveal (unwrapped),
  /// taken once.
  ({int line, int column})? takeSideReveal() {
    final reveal = _state.sideReveal;
    if (reveal != null) {
      _state
        ..sideReveal = null
        ..side = null;
    }
    return reveal;
  }

  /// The long-line chunk the last layout kept under the text area's left
  /// edge, its x moved by the horizontal scroll since (B.2.6).
  ({int line, int chunk, double dx})? carriedSide(LayoutInputs inputs) {
    final side = _state.side;
    if (side == null) return null;
    final dx = side.dx - (inputs.horizontal.pixels - side.at);
    return (line: side.line, chunk: side.chunk, dx: dx);
  }

  /// A layout cycle held [anchor] through [walk] and lands at offsets [y]
  /// and [x]: the next cycle carries the same anchors.
  void keep(
    LayoutInputs inputs,
    ScrollAnchor anchor,
    WalkResult walk, {
    required double y,
    required double x,
  }) {
    final doc = inputs.model.doc;
    final column = walk.line == anchor.line
        ? anchor.offset - doc.lineStart(anchor.line)
        : 0;
    _state.kept = KeptAnchor(
      line: walk.line,
      column: column,
      dy: anchor.dy,
      span: walk.span * inputs.geometry.lineHeight,
      at: y,
    );
    final side = inputs.wrap ? null : carriedSide(inputs);
    _state.side = side == null
        ? null
        : SideAnchor(line: side.line, chunk: side.chunk, dx: side.dx, at: x);
  }

  /// A box attaches. A controller that had a view comes back where it
  /// was, unless a jump or reveal is pending.
  void attach(RenderBox box) {
    _box = box;
    _rows = RowsInView.empty;
    _geometry = null;
    _state.reattach();
  }

  /// The box detaches; the last layout is kept as the place.
  void detach() {
    _box = null;
    _rows = RowsInView.empty;
    _geometry = null;
  }

  /// A layout laid out [rows] at [geometry]: the top line is recorded,
  /// and the anchors the next layout keeps.
  void laidOut(RowsInView rows, FrameGeometry geometry) {
    _rows = rows;
    _geometry = geometry;
    for (final p in rows.pieces) {
      if (p.top + p.rows * geometry.lineHeight > geometry.padding.top) {
        _place = CodePlace(
          topLine: p.line,
          line: _place.line,
          column: _place.column,
        );
        break;
      }
    }
    _state.pick(rows, geometry);
  }

  /// The rows the last layout laid out.
  RowsInView get rows => _rows;

  void _mapTop(int Function(int line) map) {
    _place = CodePlace(
      topLine: map(_place.topLine),
      line: _place.line,
      column: _place.column,
    );
  }
}
