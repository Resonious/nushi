import 'dart:typed_data';

import 'package:flutter/gestures.dart' show kPrimaryButton;

import 'package:nushi/controls/hover_card.dart';
import 'package:nushi/editor/change_marks.dart';
import 'package:nushi/editor/line_changes.dart';
import 'package:nushi/editor/line_follow.dart';
import 'package:nushi/files/marks_base.dart' show MarksFrom;
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/theme.dart';
import 'package:sumi/sumi.dart';

// The change marks in the code view's gutter (ADR 0131): sumi's host
// column after the line numbers, as wide as the room the read-only source
// kept for them, so code starts at the same x with or without marks. It
// paints today's bar and wedge ([paintChangeMark]) for the rows in view,
// and over each marked line a target that opens its card, built in the
// view's layout so it is there in the frame its mark is painted. A folded
// header's row shows the strongest mark of its lines (ADR 0131's
// amendment of 2026-12-04, spec C.1.3), so a change folded away still
// shows; a press on it unfolds, then opens its card.

/// The change marks' column of a code view of [controller]: each line's
/// [cells] (`markCells`, none until set), painted in [tokens]' colours.
final class ChangeMarkColumn extends ChangeNotifier with GutterColumn {
  /// A column with no marks yet.
  new({required this.controller, required this._tokens});

  /// The view's controller, for where a run's lines are on screen.
  CodeTextController controller;

  /// The column's width: the room between a number and its text.
  static const double width = markGap + markBar + markRoom;

  /// Tests: how often a folded row's marks were looked up in, and the
  /// look-ups built (once for each cell list), to bound a paint's work.
  @visibleForTesting
  static int debugSpanProbes = 0;
  @visibleForTesting
  static int debugSpansBuilt = 0;

  /// Each line's mark, null for a line with none.
  List<MarkCell?> get cells => _cells;
  List<MarkCell?> _cells = const [];
  set cells(List<MarkCell?> value) {
    if (identical(value, _cells)) return;
    _cells = value;
    _spans = null;
    _opened = null;
    notifyListeners();
  }

  /// Where the marks are, for a folded row's: built the first time one
  /// is asked for after [cells] change, so a file never folded pays
  /// nothing.
  _Spans? _spans;

  /// The folded row whose mark was pressed, and the mark it showed: its
  /// fold is open now, and its target keeps that mark, so the card shows
  /// what was folded away, until the card goes.
  ({int line, MarkCell cell})? _opened;

  /// The edits since [cells] were worked out, which the cells follow
  /// until they are again (spec L2); null: none.
  LineFollow? get follow => _follow;
  LineFollow? _follow;
  set follow(LineFollow? value) {
    _follow = value;
    notifyListeners();
  }

  /// Tells the column its [follow] took another edit.
  void followed() => notifyListeners();

  /// [line]'s mark as the text stands now: its cell's line, followed
  /// through the edits since; null for a line an edit made.
  MarkCell? cellAt(int line) {
    final old = _follow?.oldLine(line) ?? line;
    return old < 0 ? null : _cells.elementAtOrNull(old);
  }

  /// [row]'s mark: its line's, or a folded header's strongest.
  MarkCell? _markOf(GutterRow row) {
    if (row.lastLine <= row.line) return cellAt(row.line);
    final first = _follow?.oldLine(row.line) ?? row.line;
    final last = _follow?.oldLine(row.lastLine) ?? row.lastLine;
    if (first < 0 || last < first) return null;
    return (_spans ??= _Spans(_cells)).strongest(first, last);
  }

  void _unfold(int line, MarkCell cell) {
    _opened = (line: line, cell: cell);
    controller.unfold(line);
  }

  void _closed() {
    _opened = null;
    notifyListeners(); // the row's target goes back to its own mark
  }

  /// The colours the marks are painted in.
  Tokens get tokens => _tokens;
  Tokens _tokens;
  set tokens(Tokens value) {
    if (value == _tokens) return;
    _tokens = value;
    notifyListeners();
  }

  @override
  GutterSide get side => GutterSide.after;

  @override
  double widthFor(GutterMetrics m) => width;

  @override
  void paint(
    Canvas canvas,
    Rect column,
    List<GutterRow> rows,
    GutterMetrics m,
  ) {
    for (final row in rows) {
      final cell = _markOf(row);
      if (cell == null) continue;
      paintChangeMark(
        canvas,
        Rect.fromLTWH(
          column.left,
          column.top + row.top,
          column.width,
          row.height,
        ),
        cell,
        markGap,
        _tokens,
      );
    }
  }

  @override
  Widget? cellOverlay(BuildContext context, GutterRow row, Rect cell) {
    final folded = row.lastLine > row.line;
    final opened = _opened?.line == row.line ? _opened : null;
    final mark = !folded && opened != null ? opened.cell : _markOf(row);
    if (mark == null) return null;
    return _MarkTarget(
      cell: mark,
      controller: controller,
      onPress: folded ? () => _unfold(row.line, mark) : null,
      onHide: opened == null ? null : _closed,
    );
  }
}

/// Where a cell list's marks are, as counts up to each line, so a folded
/// row's strongest mark is found in O(log lines) at any fold's size: a
/// paint or a scroll does no work that grows with the hidden lines.
final class _Spans {
  new(this._cells)
    : _changed = _upTo(_cells, (c) => c.bar?.kind == MarkKind.changed),
      _added = _upTo(_cells, (c) => c.bar?.kind == MarkKind.added),
      _removed = _upTo(_cells, (c) => c.top != null) {
    ChangeMarkColumn.debugSpansBuilt++;
  }

  final List<MarkCell?> _cells;
  final Int32List _changed;
  final Int32List _added;
  final Int32List _removed;

  /// How many of [cells] up to each line (`[i]` counts lines before i)
  /// [test] holds for.
  static Int32List _upTo(List<MarkCell?> cells, bool Function(MarkCell) test) {
    final out = Int32List(cells.length + 1);
    for (var i = 0; i < cells.length; i++) {
      final c = cells[i];
      out[i + 1] = out[i] + (c != null && test(c) ? 1 : 0);
    }
    return out;
  }

  /// The first line of [first]..[last] [upTo] counts, or null.
  static int? _firstIn(Int32List upTo, int first, int last) {
    if (first > last || upTo[last + 1] == upTo[first]) return null;
    var lo = first;
    var hi = last;
    while (lo < hi) {
      ChangeMarkColumn.debugSpanProbes++;
      final mid = (lo + hi) >> 1;
      if (upTo[mid + 1] > upTo[first]) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  /// The strongest mark of lines [line]..[last], a folded header's: a
  /// bar if any line has one (a changed run's over an added one's, the
  /// first of them), the header's own wedge on top, and a wedge at the
  /// foot where lines went inside; null with none.
  MarkCell? strongest(int line, int last) {
    if (line >= _cells.length) return null;
    final end = last < _cells.length ? last : _cells.length - 1;
    final bar = _firstIn(_changed, line, end) ?? _firstIn(_added, line, end);
    final went = _firstIn(_removed, line + 1, end);
    final top = _cells[line]?.top;
    final bottom = went != null ? _cells[went]!.top : _cells[end]?.bottom;
    if (bar == null && top == null && bottom == null) return null;
    return MarkCell(
      bar: bar == null ? null : _cells[bar]!.bar,
      top: top,
      bottom: bottom,
    );
  }
}

/// Where the pointer finds a line's mark: hovered (after a moment) or
/// clicked, its card, kept clear of its whole run's lines on screen so
/// what they say now stays in sight beside what they were.
class _MarkTarget extends StatelessWidget {
  const new({
    required this.cell,
    required this.controller,
    this.onPress,
    this.onHide,
  });

  final MarkCell cell;
  final CodeTextController controller;

  /// A folded row's: runs as the press starts, so the fold is open by the
  /// time the click shows the card.
  final VoidCallback? onPress;
  final VoidCallback? onHide;

  Rect _around(BuildContext context) {
    final box = context.findRenderObject();
    final own = box is RenderBox && box.attached && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : Rect.zero;
    final run = cell.bar;
    if (run == null || run.count == 0) return own;
    final lines = controller.globalRectOfLines(
      run.first,
      run.first + run.count - 1,
    );
    return lines == null ? own : lines.expandToInclude(own);
  }

  @override
  Widget build(BuildContext context) {
    final against = MarksAgainst.maybeOf(context);
    final press = onPress;
    final card = HoverCard(
      showOnTap: true,
      above: 300,
      around: () => _around(context),
      onHide: onHide,
      card: (_) => ChangeCard(
        marks: cell.marks,
        from: against?.from ?? MarksFrom.lastCommit,
        against: against?.against ?? '',
        isNew: against?.isNew ?? false,
      ),
      child: const MouseRegion(
        cursor: SystemMouseCursors.click,
        child: SizedBox.expand(),
      ),
    );
    // A Listener on every row, so the target keeps its state (its card)
    // as its row unfolds and its press goes.
    // A primary press only: a right-click is the menu's, not an unfold.
    return Listener(
      onPointerDown: press == null
          ? null
          : (e) {
              if (e.buttons == kPrimaryButton) press();
            },
      child: card,
    );
  }
}
