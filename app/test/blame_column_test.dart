import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/blame.dart';
import 'package:nushi/editor/blame_column.dart';
import 'package:nushi/editor/blame_gutter.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/theme.dart';
import 'package:sumi/sumi.dart';

import 'blame_cells_test.dart' show blameRun;
import 'harness.dart';

/// What a column paints: its hairlines' boxes and how many words.
final class _Canvas extends Fake implements Canvas {
  final lines = <Rect>[];
  int words = 0;

  @override
  void drawRect(Rect rect, Paint paint) => lines.add(rect);

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) => words++;
}

GutterMetrics _metrics({
  double width = 1200,
  TextScaler scaler = TextScaler.noScaling,
}) => GutterMetrics(
  lineHeight: 17,
  column: 7.2,
  textScaler: scaler,
  viewportWidth: width,
  lineCount: 6,
);

GutterRow _row(int line, double top) => GutterRow(
  line: line,
  lastLine: line,
  top: top,
  height: 17,
  lineHeight: 17,
  hasCaret: false,
);

const _first = 'c0ffee00c0ffee00c0ffee00c0ffee00c0ffee00';
const _second = 'decade00decade00decade00decade00decade00';

/// Six lines: a run of three, a run of two, one not committed.
List<BlameCell> _cells() {
  final a = blameRun(
    1,
    3,
    _first,
    'Ada Example',
    const Duration(days: 40),
    'Add the reader',
  );
  final b = blameRun(
    4,
    2,
    _second,
    'Kenji Sample',
    const Duration(hours: 5),
    'Fix the count',
  );
  return [
    BlameCell(a, first: true),
    BlameCell(a, first: false),
    BlameCell(a, first: false),
    BlameCell(b, first: true),
    BlameCell(b, first: false),
    const BlameCell(null, first: true),
  ];
}

void main() {
  late BlameColumn column;
  final opened = <String>[];

  setUp(() {
    opened.clear();
    column = BlameColumn(
      theme: const NushiTheme(Tokens.dark),
      onOpen: opened.add,
    );
  });

  tearDown(() => column.dispose());

  test("left of the numbers; as wide as Blame's room, the code moving "
      'once, wider with the text, the ages alone in a narrow view', () {
    expect(column.side, GutterSide.before);
    expect(column.widthFor(_metrics()), blameRoom + blameGap);
    expect(
      column.widthFor(_metrics(scaler: const TextScaler.linear(1.5))),
      1.5 * blameRoom + blameGap,
    );
    final narrow = column.widthFor(_metrics(width: 400));
    expect(narrow, lessThan(blameRoom / 2 + blameGap));
    expect(narrow, greaterThanOrEqualTo(blameAgeRoom + blameGap));
  });

  test("paints each run's first line: a hairline over it but the first, "
      "the author and the age; the run's other lines nothing", () {
    column.cells = _cells();
    final m = _metrics();
    final width = column.widthFor(m) - blameGap;
    final canvas = _Canvas();
    const box = Rect.fromLTWH(24, 0, blameRoom + blameGap, 400);
    column.paint(canvas, box, [
      for (var i = 0; i < 6; i++) _row(i, 17.0 * i),
    ], m);
    expect(canvas.lines, [
      Rect.fromLTWH(24, 17.0 * 3, width, 1),
      Rect.fromLTWH(24, 17.0 * 5, width, 1),
    ]);
    // A name and an age on each committed run's first line, one line's
    // "Not committed".
    expect(canvas.words, 5);
  });

  test('new cells or another theme tell the view; the same ones nothing', () {
    var told = 0;
    column.addListener(() => told++);
    final cells = _cells();
    column
      ..cells = cells
      ..cells = cells;
    expect(told, 1);
    column.theme = const NushiTheme(Tokens.dark);
    expect(told, 1);
    column.theme = const NushiTheme(Tokens.light);
    expect(told, 2);
  });

  testWidgets("a run's first line has its entry, a press opening the "
      'commit; its other lines none', (tester) async {
    column
      ..cells = _cells()
      ..widthFor(_metrics());
    const cell = Rect.fromLTWH(0, 0, blameRoom + blameGap, 17);
    final root = tester.binding.rootElement!;
    expect(column.cellOverlay(root, _row(1, 17), cell), isNull);
    final entry = column.cellOverlay(root, _row(3, 51), cell)!;
    await tester.pumpWidget(
      themed(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(size: cell.size, child: entry),
        ),
      ),
    );
    expect(find.byType(BlameEntry), findsOne);
    expect(tester.getSize(find.byType(BlameEntry)), const Size(blameRoom, 17));
    await tester.tap(find.byType(BlameEntry));
    await tester.pump();
    expect(opened, [_second]);
  });
}
