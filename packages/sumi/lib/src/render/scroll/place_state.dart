import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:meta/meta.dart';
import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';

/// The vertical anchor a layout kept for the next one (B.5.1): [column]
/// of [line] whose row stood [dy] down the box, [span] pixels from that
/// row to its piece's end, with the vertical offset at [at].
@immutable
final class KeptAnchor {
  /// A kept anchor.
  const new({
    required this.line,
    required this.column,
    required this.dy,
    required this.span,
    required this.at,
  });

  /// The anchor's line.
  final int line;

  /// The column whose row is the anchor row (0: the line's first row).
  final int column;

  /// The anchor row's y in the box.
  final double dy;

  /// Pixels from the anchor row's top to its piece's bottom.
  final double span;

  /// The vertical offset's pixels when it was kept.
  final double at;
}

/// The chunk of an unwrapped long line under the text area's left edge
/// (B.2.6): [chunk] of [line] whose left edge stood [dx] right of the text
/// area's, with the horizontal offset at [at].
@immutable
final class SideAnchor {
  /// A kept side anchor.
  const new({
    required this.line,
    required this.chunk,
    required this.dx,
    required this.at,
  });

  /// The long line.
  final int line;

  /// The chunk.
  final int chunk;

  /// Its left edge's x from the text area's left edge.
  final double dx;

  /// The horizontal offset's pixels when it was kept.
  final double at;
}

/// What the next layout lands, asked for between layouts.
sealed class PlaceRequest {
  const new();
}

/// A line at the top of the text area (a restore, B-SCROLL-11).
final class TopLineRequest extends PlaceRequest {
  /// [line] at the top.
  const new(this.line);

  /// The line.
  final int line;
}

/// [column] of [line] at [at] of the viewport's height (B.5.2, B.5.3).
final class RevealRequest extends PlaceRequest {
  /// A reveal.
  const new(this.line, this.column, this.at);

  /// The line.
  final int line;

  /// The column.
  final int column;

  /// The fraction of the viewport's height its row lands at.
  final double at;
}

/// The least scroll that shows the caret (a command's `scrollIntoView`).
final class CaretRequest extends PlaceRequest {
  /// The caret's reveal.
  const new();
}

/// The kept anchor where it stood (a controller attached again).
final class HoldRequest extends PlaceRequest {
  /// [kept] held.
  const new(this.kept);

  /// The anchor.
  final KeptAnchor kept;
}

/// What a view's place keeps between layouts: the request the next layout
/// lands, the anchors it holds, and the model's changes they follow.
final class PlaceState {
  CodeModel? _model;
  void Function(int Function(int line) map)? _also;

  /// The request the next layout lands.
  PlaceRequest? pending;

  /// The horizontal reveal of the request the next walk lands.
  ({int line, int column})? sideReveal;

  /// The vertical anchor kept by the last layout.
  KeptAnchor? kept;

  /// The side anchor kept by the last layout (unwrapped only).
  SideAnchor? side;

  /// Whether the view had focus in the last layout.
  bool focused = false;

  /// Whether lines wrapped in the last layout.
  bool wrap = true;

  /// Follows [model]'s changes from now on; [also] maps what else the
  /// place keeps by line.
  void bind(CodeModel model, void Function(int Function(int) map) also) {
    _also = also;
    if (identical(model, _model)) return;
    _model?.removeListener(_changed);
    _model = model;
    model.addListener(_changed);
  }

  /// The offset moved [by] pixels without a scroll (a clamp): the kept
  /// anchor ([vertical]) or side anchor keeps its place in the box.
  void shiftKept(double by, {required bool vertical}) {
    final k = kept;
    final s = side;
    if (vertical && k != null) {
      kept = KeptAnchor(
        line: k.line,
        column: k.column,
        dy: k.dy,
        span: k.span,
        at: k.at + by,
      );
    } else if (!vertical && s != null) {
      side = SideAnchor(line: s.line, chunk: s.chunk, dx: s.dx, at: s.at + by);
    }
  }

  /// A controller attached again: the kept anchor holds where it stood,
  /// and the side anchor at the new offset's 0.
  void reattach() {
    final k = kept;
    if (pending == null && k != null) pending = HoldRequest(k);
    final s = side;
    if (s != null) {
      side = SideAnchor(line: s.line, chunk: s.chunk, dx: s.dx, at: 0);
    }
  }

  void _changed(CodeUpdate update) {
    if (update.docChanged && update.splices.list.isNotEmpty) {
      final count = update.after.doc.lineCount;
      int map(int line) => mapLine(update.splices, line, count);
      final k = kept;
      if (k != null) {
        final to = update.splices.mapLine(k.line);
        kept = KeptAnchor(
          line: map(k.line),
          column: to < 0 ? 0 : k.column,
          dy: k.dy,
          span: k.span,
          at: k.at,
        );
      }
      final s = side;
      if (s != null) {
        side = SideAnchor(
          line: map(s.line),
          chunk: s.chunk,
          dx: s.dx,
          at: s.at,
        );
      }
      pending = switch (pending) {
        TopLineRequest(:final line) => TopLineRequest(map(line)),
        RevealRequest(:final line, :final column, :final at) => RevealRequest(
          map(line),
          column,
          at,
        ),
        final other => other,
      };
      _also?.call(map);
    }
    if (update.scrollIntoView) pending = const CaretRequest();
  }

  /// Picks the anchors the next layout holds from [rows] at [geometry]:
  /// the caret's row when the view has focus and the caret's row is in
  /// view, else the top row (B.5.1); unwrapped, the chunk of the first
  /// long line in view under the text area's left edge.
  void pick(RowsInView rows, FrameGeometry geometry) {
    final lh = geometry.lineHeight;
    final h = geometry.size.height;
    kept = null;
    final model = _model;
    if (focused && model != null) {
      final pos = model.doc.posAt(model.selection.primary.head);
      final pieces = rows.pieces;
      for (var i = 0; i < pieces.length; i++) {
        final p = pieces[i];
        if (p.line != pos.line) continue;
        final end = p.layout.start + p.layout.length;
        if (pos.column < p.layout.start || pos.column > end) continue;
        // At a chunk edge the later chunk holds it, as the walk lays the
        // anchor out (B.5.1).
        if (pos.column == end &&
            i + 1 < pieces.length &&
            pieces[i + 1].line == p.line &&
            pieces[i + 1].layout.start == end) {
          continue;
        }
        final y =
            p.top + p.layout.caretRect(pos.column, CaretBias.downstream).top;
        if (y >= 0 && y + lh <= h) {
          kept = KeptAnchor(
            line: pos.line,
            column: pos.column,
            dy: y,
            span: lh,
            at: geometry.scrollY,
          );
        }
        break;
      }
    }
    if (kept == null) {
      // The row crossing the text area's top edge, by its first character.
      final top = geometry.padding.top;
      for (final p in rows.pieces) {
        if (p.top + p.rows * lh <= top) continue;
        final rowIn = math.max(0, ((top - p.top) / lh).floor());
        kept = KeptAnchor(
          line: p.line,
          column: wrap
              ? p.layout.offsetAt(Offset(0, (rowIn + 0.5) * lh)).column
              : 0,
          dy: p.top + rowIn * lh,
          span: (p.rows - rowIn) * lh,
          at: geometry.scrollY,
        );
        break;
      }
    }
    side = wrap ? null : _pickSide(rows, geometry);
  }

  SideAnchor? _pickSide(RowsInView rows, FrameGeometry geometry) {
    final model = _model;
    if (model == null) return null;
    final x = geometry.scrollX;
    final h = geometry.size.height;
    final lh = geometry.lineHeight;
    int? line;
    RowInView? under;
    for (final p in rows.pieces) {
      if (line != null && p.line != line) break;
      if (p.top >= h || p.top + p.rows * lh <= 0) continue;
      if (line == null) {
        if (!model.doc.isLongLine(p.line)) continue;
        line = p.line;
      }
      under = p;
      if (p.left + p.layout.widthPx > x) break;
    }
    if (line == null || under == null) return null;
    return SideAnchor(
      line: line,
      chunk: under.chunk,
      dx: under.left - x,
      at: x,
    );
  }
}

/// [line] of the document before a change, in the document after it:
/// moved by the splices before it, or, inside a splice, kept at its index
/// in the splice, clamped to the lines the splice made: the line number
/// held, as a caret's is (A.3.3, O13).
int mapLine(LineSplices splices, int line, int lineCount) {
  final to = splices.mapLine(line);
  if (to >= 0) return to;
  var delta = 0;
  for (final s in splices.list) {
    if (line < s.fromLine + s.oldCount) {
      final first = s.fromLine + delta;
      final last = s.newCount > 0 ? s.newCount - 1 : 0;
      final at = first + math.min<int>(line - s.fromLine, last);
      return at.clamp(0, lineCount - 1);
    }
    delta += s.newCount - s.oldCount;
  }
  return line.clamp(0, lineCount - 1);
}
