import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/change_mark_column.dart';
import 'package:nushi/editor/change_marks.dart';
import 'package:nushi/editor/line_changes.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/theme.dart';
import 'package:sumi/sumi.dart';

import 'harness.dart';

/// What a column paints: its bars' boxes and colours (ARGB), and how
/// many wedges.
final class _Canvas extends Fake implements Canvas {
  final bars = <(Rect, int)>[];
  int wedges = 0;

  @override
  void drawRect(Rect rect, Paint paint) =>
      bars.add((rect, paint.color.toARGB32()));

  @override
  void drawPath(Path path, Paint paint) => wedges++;
}

const _metrics = GutterMetrics(
  lineHeight: 17,
  column: 7.2,
  textScaler: TextScaler.noScaling,
  viewportWidth: 900,
  lineCount: 40,
);

GutterRow _row(int line, double top, {int rows = 1}) => GutterRow(
  line: line,
  lastLine: line,
  top: top,
  height: rows * 17.0,
  lineHeight: 17,
  hasCaret: false,
);

void main() {
  late CodeTextController controller;
  late ChangeMarkColumn column;

  setUp(() {
    controller = CodeTextController(
      List.generate(40, (i) => 'line $i of the test text').join('\n'),
      readOnly: true,
    );
    column = ChangeMarkColumn(controller: controller, tokens: Tokens.dark);
  });

  tearDown(() {
    column.dispose();
    controller.dispose();
  });

  test('after the numbers, as wide as the room the marks always had, so '
      'code starts at the same x with or without them', () {
    expect(column.side, GutterSide.after);
    expect(column.widthFor(_metrics), markGap + markBar + markRoom);
    expect(column.widthFor(_metrics), 14);
  });

  test("paints each marked row's bar its whole height, and a removed "
      "run's wedge, in the marks' colours; nothing for the rest", () {
    const changed = LineMark(MarkKind.changed, 3, 2, ['old three', 'old four']);
    const added = LineMark(MarkKind.added, 8, 1);
    const removed = LineMark(MarkKind.removed, 12, 0, ['gone']);
    column.cells = markCells([changed, added, removed], 40);
    final canvas = _Canvas();
    const box = Rect.fromLTWH(60, 0, 14, 600);
    column.paint(canvas, box, [
      _row(2, 0),
      _row(3, 17),
      _row(4, 34, rows: 2), // a wrapped line: two rows
      _row(8, 68),
      _row(12, 85),
    ], _metrics);
    expect(canvas.bars, [
      (
        const Rect.fromLTWH(60 + markGap, 17, markBar, 17),
        Tokens.dark.accentInk.toARGB32(),
      ),
      (
        const Rect.fromLTWH(60 + markGap, 34, markBar, 34),
        Tokens.dark.accentInk.toARGB32(),
      ),
      (
        const Rect.fromLTWH(60 + markGap, 68, markBar, 17),
        Tokens.dark.done.toARGB32(),
      ),
    ]);
    expect(canvas.wedges, 1);
  });

  test('a new set of cells or tokens tells the view; the same ones '
      'tell nothing', () {
    var told = 0;
    column.addListener(() => told++);
    final cells = markCells([const LineMark(MarkKind.added, 0, 1)], 40);
    column
      ..cells = cells
      ..cells = cells;
    expect(told, 1);
    column.tokens = Tokens.dark;
    expect(told, 1);
    column.tokens = Tokens.light;
    expect(told, 2);
  });

  testWidgets('a marked line has a target that opens its card; an unmarked '
      'one has none', (tester) async {
    column.cells = markCells([
      const LineMark(MarkKind.changed, 1, 1, ['the old second line']),
    ], 40);
    const cell = Rect.fromLTWH(0, 0, 14, 17);
    expect(
      column.cellOverlay(tester.binding.rootElement!, _row(0, 0), cell),
      isNull,
    );
    late Widget target;
    await tester.pumpWidget(
      themed(
        Builder(
          builder: (context) {
            target = column.cellOverlay(context, _row(1, 17), cell)!;
            return Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: 14, height: 17, child: target),
            );
          },
        ),
      ),
    );
    expect(find.byType(ChangeCard), findsNothing);
    await tester.tap(find.byWidget(target));
    await tester.pumpAndSettle();
    expect(find.byType(ChangeCard), findsOne);
    expect(find.textContaining('the old second line'), findsOne);
  });
}
