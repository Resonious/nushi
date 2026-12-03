import 'package:nushi/change_marks.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/hover_card.dart';
import 'package:nushi/line_changes.dart';
import 'package:nushi/marks_base.dart' show MarksFrom;
import 'package:nushi/theme/theme.dart';
import 'package:sumi/sumi.dart';

// The change marks in the code view's gutter (ADR 0131): sumi's host
// column after the line numbers, as wide as the room the read-only source
// kept for them, so code starts at the same x with or without marks. It
// paints today's bar and wedge ([paintChangeMark]) for the rows in view,
// and over each marked line a target that opens its card, built in the
// view's layout so it is there in the frame its mark is painted.

/// The change marks' column of a code view of [controller]: each line's
/// [cells] (`markCells`, none until set), painted in [tokens]' colours.
final class ChangeMarkColumn extends ChangeNotifier with GutterColumn {
  /// A column with no marks yet.
  new({required this.controller, required this._tokens});

  /// The view's controller, for where a run's lines are on screen.
  CodeTextController controller;

  /// The column's width: the room between a number and its text.
  static const double width = markGap + markBar + markRoom;

  /// Each line's mark, null for a line with none.
  List<MarkCell?> get cells => _cells;
  List<MarkCell?> _cells = const [];
  set cells(List<MarkCell?> value) {
    if (identical(value, _cells)) return;
    _cells = value;
    notifyListeners();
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
      final cell = _cells.elementAtOrNull(row.line);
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
  Widget? cellOverlay(BuildContext context, GutterRow row, Rect cell) =>
      switch (_cells.elementAtOrNull(row.line)) {
        final mark? => _MarkTarget(cell: mark, controller: controller),
        null => null,
      };
}

/// Where the pointer finds a line's mark: hovered (after a moment) or
/// clicked, its card, kept clear of its whole run's lines on screen so
/// what they say now stays in sight beside what they were.
class _MarkTarget extends StatelessWidget {
  const new({required this.cell, required this.controller});

  final MarkCell cell;
  final CodeTextController controller;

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
    return HoverCard(
      showOnTap: true,
      above: 300,
      around: () => _around(context),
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
  }
}
