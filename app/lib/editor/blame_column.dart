import 'dart:async' show FutureOr;

import 'package:nushi/editor/blame.dart';
import 'package:nushi/editor/blame_gutter.dart';
import 'package:nushi/editor/line_follow.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/theme.dart';
import 'package:sumi/sumi.dart';

// The Blame gutter in the code view (issue #78): sumi's host column left
// of the line numbers, painted with the read-only source's look
// ([paintBlame], [BlameLook]) for the rows in view, and each run's entry
// ([BlameEntry]) over its first line, built in the view's layout; a run
// whose first lines a fold hides is named on its first shown row. Its
// width hangs on the view's width and the text scaler alone, so the code
// moves once, as Blame turns on.

/// The Blame column of a code view: each line's [cells] (`blameCells`,
/// none until set) in [theme]'s look; a press on a run's entry opens its
/// commit ([onOpen]).
final class BlameColumn extends ChangeNotifier with GutterColumn {
  /// A column with no cells yet.
  new({required this._theme, required this.onOpen});

  /// What a press on a run's entry does with its commit's id.
  FutureOr<void> Function(String commit) onOpen;

  /// The view whose folds it reads; null: nothing is folded.
  CodeTextController? controller;

  /// Each line's cell.
  List<BlameCell> get cells => _cells;
  List<BlameCell> _cells = const [];
  set cells(List<BlameCell> value) {
    if (identical(value, _cells)) return;
    _cells = value;
    _look = null; // the ages count to now again
    notifyListeners();
  }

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

  /// [line]'s cell as the text stands now; null for a line an edit made.
  BlameCell? _cellAt(int line) {
    final old = _follow?.oldLine(line) ?? line;
    return old < 0 ? null : _cells.elementAtOrNull(old);
  }

  /// The theme it draws in.
  NushiTheme get theme => _theme;
  NushiTheme _theme;
  set theme(NushiTheme value) {
    if (value == _theme) return;
    _theme = value;
    _look = null;
    notifyListeners();
  }

  BlameLook? _look;
  GutterMetrics? _lookAt;

  /// The look for a view of [m]: kept while the view's width, its text
  /// scaler, the theme and the cells stay.
  BlameLook _lookFor(GutterMetrics m) {
    final was = _lookAt;
    final look = _look;
    if (look != null &&
        was != null &&
        was.viewportWidth == m.viewportWidth &&
        was.textScaler == m.textScaler) {
      return look;
    }
    _lookAt = m;
    return _look = BlameLook.of(
      _theme,
      pane: m.viewportWidth,
      scaler: m.textScaler,
    );
  }

  @override
  GutterSide get side => GutterSide.before;

  @override
  double widthFor(GutterMetrics m) => _lookFor(m).width + blameGap;

  @override
  void paint(
    Canvas canvas,
    Rect column,
    List<GutterRow> rows,
    GutterMetrics m,
  ) {
    final look = _lookFor(m);
    for (final row in rows) {
      final cell = _shown(row);
      if (cell == null) continue;
      paintBlame(
        canvas,
        Rect.fromLTWH(
          column.left,
          column.top + row.top,
          look.width,
          row.height,
        ),
        cell,
        look,
        line: row.lineHeight,
        divider: row.line > 0,
      );
    }
  }

  @override
  Widget? cellOverlay(BuildContext context, GutterRow row, Rect cell) {
    final blamed = _shown(row);
    final look = _look;
    if (blamed == null || !blamed.first || look == null) return null;
    return Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: look.width,
        height: row.lineHeight,
        child: BlameEntry(cell: blamed, onOpen: onOpen),
      ),
    );
  }

  /// [row]'s cell as it shows: a run's first line, or the first shown
  /// line of a run whose first lines a fold hides, which names its run
  /// again (the row above stands for another run). O(log folds).
  BlameCell? _shown(GutterRow row) {
    final cell = _cellAt(row.line);
    if (cell == null || cell.first || row.line == 0) return cell;
    final above = controller?.folds.hiding(row.line - 1);
    if (above == null) return cell;
    final over = _cellAt(above.header);
    if (identical(over?.run, cell.run)) return cell;
    return BlameCell(cell.run, first: true);
  }
}
