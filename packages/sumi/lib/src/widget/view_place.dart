import 'package:flutter/rendering.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/text/pos.dart';
import 'package:sumi/src/widget/code_place.dart';

/// The controller's place in its view (B.5, B.12.2): the last known top
/// line, the jump or reveal the next layout lands, and the rows of the
/// last layout for geometry questions. It outlives the render box: while
/// detached, `reveal` and `goTo` record a pending anchor applied at the
/// next attach, and `place` is the last known one. Internal.
// Lane (b) fills the bodies; the signatures are frozen at S2.
final class ViewPlace {
  /// A place that opens at [initial], if given.
  new({CodePlace? initial}) : _place = initial ?? const CodePlace();

  CodePlace _place;
  RenderBox? _box;
  RowsInView _rows = RowsInView.empty;

  /// The box attached, if any.
  RenderBox? get box => _box;

  /// The place: the top line of the last layout (or the one asked for,
  /// before any) and [model]'s caret.
  CodePlace place(CodeModel model) {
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
    _place = place;
    goTo(model, place.line, column: place.column);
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
    if (select) {
      final s = model.state;
      model.dispatch(
        s.update(
          selection: CodeSelection.single(
            SelectionRange(range.start, range.end),
          ),
        ),
      );
    }
    _box?.markNeedsLayout();
    return Revealed.shown;
  }

  /// B.5.2's jump: the caret at [line], [column], revealed at 0.3 when out
  /// of view.
  void goTo(CodeModel model, int line, {int column = 0}) {
    final doc = model.doc;
    final l = line.clamp(0, doc.lineCount - 1);
    final at = doc.offsetAt(CodePos(l, column.clamp(0, doc.lineLength(l))));
    model.dispatch(model.state.update(selection: CodeSelection.caret(at)));
    _box?.markNeedsLayout();
  }

  /// The rows of lines [first] to [last] in view, in global coordinates;
  /// null when none is in view or no box is attached.
  Rect? globalRectOfLines(int first, int last) => null;

  /// The anchor a layout takes when a jump, reveal or restore is pending;
  /// null otherwise. Called by the row walk (lane (b)).
  ScrollAnchor? takePending(LayoutInputs inputs) => null;

  /// A box attaches.
  void attach(RenderBox box) {
    _box = box;
    _rows = RowsInView.empty;
  }

  /// The box detaches; the last layout is kept as the place.
  void detach() {
    _box = null;
    _rows = RowsInView.empty;
  }

  /// A layout laid out [rows] at [geometry]: the top line is recorded.
  void laidOut(RowsInView rows, FrameGeometry geometry) {
    _rows = rows;
    for (final p in rows.pieces) {
      if (p.top + p.rows * geometry.lineHeight > geometry.padding.top) {
        _place = CodePlace(
          topLine: p.line,
          line: _place.line,
          column: _place.column,
        );
        return;
      }
    }
  }

  /// The rows the last layout laid out.
  RowsInView get rows => _rows;
}
