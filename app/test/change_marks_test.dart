import 'dart:convert';
import 'dart:ui' show PictureRecorder;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/hover_card.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/editor/change_mark_column.dart';
import 'package:nushi/editor/change_marks.dart';
import 'package:nushi/editor/line_changes.dart';
import 'package:nushi/editor/source_editor.dart';
import 'package:nushi/editor/sumi_view.dart' show CodeTextView;
import 'package:nushi/files/line_base.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/theme/theme.dart';
import 'package:re_editor/re_editor.dart';
import 'package:sumi/sumi.dart'
    show CodeText, CodeTextController, GutterMetrics, GutterRow;

import 'fake_daemon.dart' show FakeDaemon, loadFonts;
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'shown_source.dart';

// A file's source with change marks against the chat's branch base or the
// last commit (ADR 0131):
// a bar beside added and changed lines, a wedge where lines went, and the
// card of the old lines on hover or a click; in the read-only source and
// the editor.

/// The last commit's text.
const changeBase =
    'package main\n'
    '\n'
    'import "fmt"\n'
    '\n'
    '// greet says hello.\n'
    'func greet() {\n'
    '\tfmt.Println("hi")\n'
    '}\n'
    '\n'
    'func old() {}\n'
    '\n'
    'func main() {\n'
    '\tgreet()\n'
    '}\n';

/// The text now: lines 4–6 changed, func old's two lines removed, main's
/// call changed and a function added at the end.
const changeShown =
    'package main\n'
    '\n'
    'import "fmt"\n'
    '\n'
    '// greet says hello to name.\n'
    'func greet(name string) {\n'
    '\tfmt.Println("hi", name)\n'
    '}\n'
    '\n'
    'func main() {\n'
    '\tgreet("you")\n'
    '}\n'
    '\n'
    'func extra() {}\n';

const _pad = EdgeInsets.fromLTRB(28, 22, 28, 28);

Widget _source({
  String? base = changeBase,
  String text = changeShown,
  String path = 'main.go',
  bool wrap = true,
  bool branch = false,
  MarksFrom? from,
  bool isNew = false,
  Tokens tokens = Tokens.dark,
}) => themed(
  tokens: tokens,
  MarksAgainst(
    from: from ?? (branch ? MarksFrom.branch : MarksFrom.lastCommit),
    against: branch ? 'origin/main' : '',
    isNew: isNew,
    child: SizedBox(
      width: 560,
      height: 380,
      child: readOnlyView(
        text,
        path: path,
        base: base,
        wrap: wrap,
        padding: _pad,
      ),
    ),
  ),
);

/// The marks' cells, by the line each is on, top to bottom: the code
/// view's change column's, or `SourceView`'s marks'.
List<MarkCell> _cells(WidgetTester tester) {
  if (codeTextReadOnly) {
    final column = tester
        .widget<CodeText>(find.byType(CodeText))
        .gutters
        .whereType<ChangeMarkColumn>()
        .single;
    return column.cells.nonNulls.toList();
  }
  final marks = tester.widgetList<ChangeMark>(find.byType(ChangeMark)).toList()
    ..sort(
      (a, b) => tester
          .getTopLeft(find.byWidget(a))
          .dy
          .compareTo(tester.getTopLeft(find.byWidget(b)).dy),
    );
  return [for (final m in marks) m.cell];
}

/// Where the pointer finds a line's mark: the code view's target over
/// its gutter cell, or `SourceView`'s mark.
Finder get _marks => codeTextReadOnly
    ? find.descendant(
        of: find.byType(CodeText),
        matching: find.byType(HoverCard),
      )
    : find.byType(ChangeMark);

Future<TestGesture> _mouse(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  return mouse;
}

void main() {
  setUpAll(loadFonts);

  for (final wrap in [true, false]) {
    testWidgets('the source marks its changed lines, wrapped $wrap', (
      tester,
    ) async {
      await tester.pumpWidget(_source(wrap: wrap));
      final cells = _cells(tester);
      // Lines 4–6 changed (three rows), the removal's wedge on main's
      // line, main's call changed, two lines added.
      expect(cells.map((c) => c.bar?.kind), [
        MarkKind.changed,
        MarkKind.changed,
        MarkKind.changed,
        null,
        MarkKind.changed,
        MarkKind.added,
        MarkKind.added,
      ]);
      expect(cells[3].top!.old, ['func old() {}', '']);
      // Each mark is on its line.
      final greet = lineOf(tester, 'func greet(name').top;
      final mark = tester.getTopLeft(_marks.at(1)).dy;
      expect(mark, closeTo(greet, 1));
    }, variant: codeViews);
  }

  testWidgets("lines removed at the end mark the last line's foot", (
    tester,
  ) async {
    // The text ends in a break, so the code view's document has an empty
    // row after the last line; the wedge stays on the last text line.
    await tester.pumpWidget(_source(base: '${changeShown}func gone() {}\n'));
    final last = _cells(tester).last;
    expect(last.bottom?.old, ['func gone() {}']);
    expect(last.top, isNull);
    if (codeTextReadOnly) {
      final column = tester
          .widget<CodeText>(find.byType(CodeText))
          .gutters
          .whereType<ChangeMarkColumn>()
          .single;
      final lines = textLines(changeShown).length;
      expect(column.cells.elementAtOrNull(lines - 1), same(last));
      expect(column.cells.elementAtOrNull(lines), isNull);
    }
  }, variant: codeViews);

  testWidgets('the code starts where it did, marks or not', (tester) async {
    for (final wrap in [true, false]) {
      await tester.pumpWidget(_source(base: null, wrap: wrap));
      final plain = lineOf(tester, 'func greet(name').left;
      await tester.pumpWidget(_source(wrap: wrap));
      expect(lineOf(tester, 'func greet(name').left, plain);
      expect(_marks, findsWidgets);
    }
  }, variant: codeViews);

  testWidgets('none without a base, for the same text, or for JSON it '
      'pretty-printed', (tester) async {
    await tester.pumpWidget(_source(base: null));
    expect(_marks, findsNothing);
    await tester.pumpWidget(_source(base: changeShown));
    expect(_marks, findsNothing);
    await tester.pumpWidget(
      _source(path: 'a.json', base: '{"a":1}', text: '{"a":2}'),
    );
    expect(_marks, findsNothing);
    // JSON already formatted shows as it is, and is marked.
    await tester.pumpWidget(
      _source(
        path: 'a.json',
        base: '{\n  "a": 1\n}\n',
        text: '{\n  "a": 2\n}\n',
      ),
    );
    expect(_marks, findsOneWidget);
  }, variant: codeViews);

  testWidgets('a base that comes later marks the lines', (tester) async {
    await tester.pumpWidget(_source(base: null));
    await tester.pumpWidget(_source());
    expect(_marks, findsNWidgets(7));
  }, variant: codeViews);

  testWidgets('the pointer on a mark shows the old lines after a moment', (
    tester,
  ) async {
    await tester.pumpWidget(_source());
    final mouse = await _mouse(tester);
    await mouse.moveTo(tester.getCenter(_marks.first));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ChangeCard), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Before'), findsOneWidget);
    expect(find.textContaining('// greet says hello.'), findsOneWidget);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.byType(ChangeCard), findsNothing);
  }, variant: codeViews);

  testWidgets('a click shows them at once, and keeps them', (tester) async {
    await tester.pumpWidget(_source());
    // The removal's wedge, on main's line.
    await tester.tap(_marks.at(3));
    await tester.pump();
    expect(find.text('2 lines removed'), findsOneWidget);
    expect(find.textContaining('func old() {}'), findsOneWidget);
    // The pointer leaving doesn't hide it; a click elsewhere does.
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ChangeCard), findsOneWidget);
    await tester.tapAt(const Offset(400, 300));
    await tester.pump();
    expect(find.byType(ChangeCard), findsNothing);
    // An added run's card says so.
    await tester.tap(_marks.last);
    await tester.pump();
    expect(find.text('New lines'), findsOneWidget);
    expect(find.text('Not in the last commit'), findsOneWidget);
  }, variant: codeViews);

  testWidgets("against the chat's branch base, the cards say so", (
    tester,
  ) async {
    await tester.pumpWidget(_source(branch: true));
    await tester.tap(_marks.first);
    await tester.pump();
    expect(find.text('Before this branch'), findsOneWidget);
    expect(find.text('Before'), findsNothing);
    await tester.tapAt(const Offset(400, 300));
    await tester.pump();
    // A removal's title reads the same either way.
    await tester.tap(_marks.at(3));
    await tester.pump();
    expect(find.text('2 lines removed'), findsOneWidget);
    await tester.tapAt(const Offset(400, 300));
    await tester.pump();
    await tester.tap(_marks.last);
    await tester.pump();
    expect(find.text('New lines'), findsOneWidget);
    expect(find.text('Added on this branch'), findsOneWidget);
  }, variant: codeViews);

  testWidgets('a new file (its base empty): every line barred, the card '
      'says New file and where it is not', (tester) async {
    await tester.pumpWidget(
      _source(base: '', branch: true, isNew: true, text: 'a\nb\nc\n'),
    );
    final cells = _cells(tester);
    expect(cells, hasLength(3));
    expect(cells.every((c) => c.bar?.kind == MarkKind.added), isTrue);
    await tester.tap(_marks.first);
    await tester.pump();
    expect(find.text('New file'), findsOneWidget);
    expect(find.text('Not in main'), findsOneWidget);
    expect(find.text('New lines'), findsNothing);
  }, variant: codeViews);

  testWidgets("from before the chat's own commits, the cards say so", (
    tester,
  ) async {
    await tester.pumpWidget(_source(from: MarksFrom.chat));
    await tester.tap(_marks.first);
    await tester.pump();
    expect(find.text('Before this chat'), findsOneWidget);
    await tester.tapAt(const Offset(400, 300));
    await tester.pump();
    await tester.tap(_marks.last);
    await tester.pump();
    expect(find.text('Added since this chat began'), findsOneWidget);
  }, variant: codeViews);

  testWidgets("near the window's foot, the card opens over its line", (
    tester,
  ) async {
    const cell = MarkCell(bar: LineMark(MarkKind.changed, 0, 1, ['was']));
    Widget at(Alignment where) => themed(
      Align(
        alignment: where,
        child: const SizedBox(
          width: 30,
          height: 17,
          child: ChangeMark(cell: cell, barX: 26),
        ),
      ),
    );
    for (final (where, under) in [
      (Alignment.topLeft, true),
      (Alignment.bottomLeft, false),
    ]) {
      await tester.pumpWidget(at(where));
      await tester.tap(find.byType(ChangeMark));
      await tester.pump();
      final mark = tester.getRect(find.byType(ChangeMark));
      final card = tester.getRect(find.byType(ChangeCard));
      if (under) {
        expect(card.top, greaterThanOrEqualTo(mark.bottom));
      } else {
        expect(card.bottom, lessThanOrEqualTo(mark.top));
      }
      await tester.tapAt(const Offset(400, 300));
      await tester.pump();
    }
  });

  testWidgets("a removal's wedge is whole in a column that ends at the bar", (
    tester,
  ) async {
    // The editor's mark column ends at the bar's right edge and clips
    // there: the wedge must fit, 7 wide, not a 3-point sliver.
    const box = Rect.fromLTWH(0, 0, markGap + markBar, 20);
    const cell = MarkCell(top: LineMark(MarkKind.removed, 1, 0, ['gone']));
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder)..clipRect(box);
    paintChangeMark(canvas, box.translate(0, 5), cell, markGap, Tokens.light);
    final image = await tester.runAsync(
      () => recorder.endRecording().toImage(7, 30),
    );
    final bytes = (await tester.runAsync(image!.toByteData))!;
    // Inked across the box (but its anti-aliased tip) on the edge's row.
    for (var x = 0; x < 6; x++) {
      expect(
        bytes.getUint8((5 * 7 + x) * 4 + 3),
        greaterThan(200),
        reason: 'column $x',
      );
    }
    image.dispose();
  });

  for (final wrap in [true, false]) {
    testWidgets("a run's card leaves its lines in sight, wrapped $wrap", (
      tester,
    ) async {
      await tester.pumpWidget(_source(wrap: wrap));
      // Lines 5–7 changed: the first one's card opens under the last.
      final run = _marks;
      await tester.tap(run.first);
      await tester.pump();
      final card = tester.getRect(find.byType(ChangeCard));
      expect(card.top, greaterThanOrEqualTo(tester.getRect(run.at(2)).bottom));
      expect(card.top, lessThan(lineOf(tester, 'func main()').bottom));
      await tester.tapAt(const Offset(400, 300));
      await tester.pump();
    }, variant: codeViews);
  }

  testWidgets("near the window's foot, a run's card opens over its first "
      'line', (tester) async {
    await tester.pumpWidget(_source());
    final run = _marks;
    final first = tester.getRect(run.first);
    // The window ends just under the run.
    viewport(tester, Size(800, tester.getRect(run.at(2)).bottom + 40));
    await tester.pump();
    await tester.tap(run.at(2));
    await tester.pump();
    expect(tester.getRect(find.byType(ChangeCard)).bottom, lessThan(first.top));
  }, variant: codeViews);

  testWidgets('a card stays in a narrow window and wraps a long line', (
    tester,
  ) async {
    viewport(tester, const Size(720, 600));
    final long = 'x' * 140;
    final cell = MarkCell(bar: LineMark(MarkKind.changed, 0, 1, [long]));
    await tester.pumpWidget(
      themed(
        Padding(
          padding: const EdgeInsets.only(left: 263, top: 40),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 30,
              height: 17,
              child: ChangeMark(cell: cell, barX: 26),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(ChangeMark));
    await tester.pump();
    final card = tester.getRect(find.byType(ChangeCard));
    expect(card.right, lessThanOrEqualTo(720 - HoverCard.margin));
    expect(card.left, 263);
    // All 140 columns are there, on more than one row.
    final line = tester.getRect(find.text(long));
    expect(line.height, greaterThan(30));
    expect(line.right, lessThanOrEqualTo(card.right));
    // At the window's right edge, it moves left, no narrower than its
    // least.
    await tester.tapAt(const Offset(10, 500));
    await tester.pumpWidget(
      themed(
        Align(
          alignment: Alignment.topRight,
          child: SizedBox(
            width: 30,
            height: 17,
            child: ChangeMark(cell: cell, barX: 26),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(ChangeMark));
    await tester.pump();
    final moved = tester.getRect(find.byType(ChangeCard));
    expect(moved.right, lessThanOrEqualTo(720 - HoverCard.margin));
    expect(moved.width, greaterThanOrEqualTo(240));
  });

  testWidgets('a card lists 40 old lines at most', (tester) async {
    final old = [for (var i = 1; i <= 50; i++) 'old line $i'];
    await tester.pumpWidget(
      themed(
        Center(
          child: ChangeCard(marks: [LineMark(MarkKind.changed, 0, 1, old)]),
        ),
      ),
    );
    expect(find.textContaining('old line 40'), findsOneWidget);
    expect(find.textContaining('old line 41'), findsNothing);
    expect(find.text('… 10 more lines'), findsOneWidget);
    expect(tester.getSize(find.byType(ChangeCard)).height, lessThan(270));
  });

  // A folded header's row (spec C.1.3, ADR 0131's amendment): its mark
  // is the strongest of its hidden lines' and its own, so a change folded
  // away still shows; a press on it unfolds, then opens its card. The
  // code view's only.
  group('a folded row', () {
    /// The view's change column and controller, `main` (9→10) folded:
    /// line 9 has only the removal's wedge, hidden line 10 a change.
    Future<(ChangeMarkColumn, CodeTextController)> folded(
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_source());
      await flushWork(tester);
      final view = tester.widget<CodeText>(find.byType(CodeText));
      final c = view.controller;
      expect(c.fold(9), isTrue);
      await tester.pumpAndSettle();
      return (view.gutters.whereType<ChangeMarkColumn>().single, c);
    }

    testWidgets('shows the strongest mark of its hidden lines', (tester) async {
      if (!codeTextReadOnly) return;
      final (column, _) = await folded(tester);
      final canvas = TestRecordingCanvas();
      const metrics = GutterMetrics(
        lineHeight: 17,
        column: 7,
        textScaler: TextScaler.noScaling,
        viewportWidth: 560,
        lineCount: 15,
      );
      column.paint(
        canvas,
        const Rect.fromLTWH(0, 0, ChangeMarkColumn.width, 340),
        const [
          GutterRow(
            line: 9,
            lastLine: 10,
            top: 0,
            height: 17,
            lineHeight: 17,
            hasCaret: false,
          ),
        ],
        metrics,
      );
      final bar = markColor(Tokens.dark, MarkKind.changed).toARGB32();
      expect(
        canvas.invocations.any(
          (i) =>
              i.invocation.memberName == #drawRect &&
              i.invocation.positionalArguments.whereType<Paint>().any(
                (p) => p.color.toARGB32() == bar,
              ),
        ),
        isTrue,
        reason: "the hidden line's change shows on the header's row",
      );
    }, variant: codeViews);

    testWidgets('a press on its mark unfolds, then opens its card', (
      tester,
    ) async {
      if (!codeTextReadOnly) return;
      final (_, c) = await folded(tester);
      // Lines 4 to 6, then the folded header's (9), then 12 and 13.
      expect(_marks, findsNWidgets(6));
      await tester.tap(_marks.at(3));
      await tester.pump();
      expect(c.folds.at(9), isNull);
      expect(find.byType(ChangeCard), findsOneWidget);
    }, variant: codeViews);

    // A right-click on its mark is no press: the fold stays.
    testWidgets('a right-click on its mark keeps the fold', (tester) async {
      if (!codeTextReadOnly) return;
      final (_, c) = await folded(tester);
      await tester.tap(_marks.at(3), buttons: kSecondaryButton);
      await tester.pump();
      expect(c.folds.at(9), isNotNull);
    }, variant: codeViews);

    // A header with no mark of its own: its folded row shows the hidden
    // change; pressed, the fold opens and the card tells what was folded
    // away, from the header's row, until it closes.
    testWidgets('its card tells what was folded away, then goes', (
      tester,
    ) async {
      if (!codeTextReadOnly) return;
      await tester.pumpWidget(
        _source(
          base: 'func tally() {\n\tcount := 1\n\treturn\n}\n',
          text: 'func tally() {\n\tcount := 7\n\treturn\n}\n',
        ),
      );
      await flushWork(tester);
      final c = tester.widget<CodeText>(find.byType(CodeText)).controller;
      expect(c.fold(0), isTrue);
      await tester.pumpAndSettle();
      expect(_marks, findsOneWidget, reason: 'the folded row');
      final header = tester.getTopLeft(_marks).dy;
      await tester.tap(_marks);
      await tester.pump();
      expect(c.folds.isEmpty, isTrue);
      expect(find.text('Before'), findsOneWidget);
      expect(find.textContaining('count := 1'), findsOneWidget);
      // The header's row keeps the card; line 1 has its own mark now.
      expect(_marks, findsNWidgets(2));
      expect(tester.getTopLeft(_marks.first).dy, header);
      await tester.tapAt(const Offset(400, 300));
      await tester.pump();
      expect(find.byType(ChangeCard), findsNothing);
      expect(_marks, findsOneWidget, reason: "line 1's own");
      expect(tester.getTopLeft(_marks).dy, greaterThan(header));
    }, variant: codeViews);

    // A paint does no work that grows with a fold's hidden lines: a
    // folded row's mark is found by binary searches over counts built
    // once a cell list.
    testWidgets('a folded row costs log lines to mark', (tester) async {
      final c = CodeTextController('', readOnly: true);
      addTearDown(c.dispose);
      final column = ChangeMarkColumn(controller: c, tokens: Tokens.dark);
      addTearDown(column.dispose);
      const lines = 10000;
      column.cells = markCells([
        for (var i = 2; i < lines - 1; i += 3) LineMark(MarkKind.added, i, 1),
        const LineMark(MarkKind.changed, 9000, 2, ['old one', 'old two']),
        const LineMark(MarkKind.removed, 5000, 0, ['gone']),
      ], lines);
      const metrics = GutterMetrics(
        lineHeight: 17,
        column: 7,
        textScaler: TextScaler.noScaling,
        viewportWidth: 560,
        lineCount: lines,
      );
      final probes = ChangeMarkColumn.debugSpanProbes;
      final built = ChangeMarkColumn.debugSpansBuilt;
      for (var frame = 0; frame < 2; frame++) {
        final canvas = TestRecordingCanvas();
        column.paint(
          canvas,
          const Rect.fromLTWH(0, 0, ChangeMarkColumn.width, 340),
          const [
            GutterRow(
              line: 0,
              lastLine: lines - 2,
              top: 0,
              height: 17,
              lineHeight: 17,
              hasCaret: false,
            ),
          ],
          metrics,
        );
        final colors = [
          for (final i in canvas.invocations)
            for (final p in i.invocation.positionalArguments.whereType<Paint>())
              p.color.toARGB32(),
        ];
        expect(
          colors,
          containsAll([
            markColor(Tokens.dark, MarkKind.changed).toARGB32(),
            markColor(Tokens.dark, MarkKind.removed).toARGB32(),
          ]),
          reason: 'changed over added, and the wedge of the lines gone',
        );
      }
      // Three searches a paint (changed, added, removed), each at most
      // ⌈log2 10000⌉ = 14 steps.
      expect(ChangeMarkColumn.debugSpanProbes - probes, lessThanOrEqualTo(84));
      expect(ChangeMarkColumn.debugSpansBuilt - built, 1);
    });
  });

  for (final (name, tokens) in [
    ('light', Tokens.light),
    ('dark', Tokens.dark),
  ]) {
    testWidgets('the gutter and a card, $name', (tester) async {
      await tester.pumpWidget(
        themed(
          tokens: tokens,
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                RepaintBoundary(
                  key: const Key('gutter'),
                  child: SizedBox(
                    width: 420,
                    height: 360,
                    child: readOnlyView(
                      changeShown,
                      path: 'main.go',
                      base: changeBase,
                      padding: _pad,
                    ),
                  ),
                ),
                const RepaintBoundary(
                  key: Key('card'),
                  child: ChangeCard(
                    from: MarksFrom.branch,
                    marks: [
                      LineMark(MarkKind.removed, 0, 0, ['func old() {}', '']),
                      LineMark(MarkKind.changed, 0, 2, [
                        '// greet says hello.',
                        'func greet() {',
                        '\tfmt.Println("hi")',
                      ]),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byKey(const Key('gutter')),
        matchesGoldenFile(
          'goldens/change_marks_gutter_${codeTextReadOnly ? 'sumi_' : ''}'
          '$name.png',
        ),
      );
      await expectLater(
        find.byKey(const Key('card')),
        matchesGoldenFile('goldens/change_marks_card_$name.png'),
      );
    }, variant: codeViews);
  }

  group('the editor', () {
    /// The editor's marked lines: re_editor's marks, or the code view's
    /// change column's cells.
    List<MarkCell?> editorCells(WidgetTester tester) => onNewEngine
        ? tester
              .widget<CodeText>(editableCode)
              .gutters
              .whereType<ChangeMarkColumn>()
              .single
              .cells
        : [
            for (final m in tester.widgetList<ChangeMark>(
              find.descendant(
                of: find.byType(SourceEditor),
                matching: find.byType(ChangeMark),
              ),
            ))
              m.cell,
          ];

    int marked(WidgetTester tester) => editorCells(tester).nonNulls.length;

    testWidgets('marks its lines, follows typing after a pause, unsaved', (
      tester,
    ) async {
      final (d, fake) = await openEditorWith(tester);
      await tester.pumpAndSettle();
      expect(marked(tester), 7);
      final base = onNewEngine
          ? tester.widget<CodeTextView>(editorView).base
          : tester.widget<SourceEditor>(editorView).base!.value;
      expect(base, changeBase);

      // A line typed at the top: a new mark once typing pauses, kept while
      // the edit is unsaved.
      final e = editOf(d);
      placeCaret(e, 0, 0);
      final firstBefore = onNewEngine
          ? editorCells(tester).indexWhere((c) => c != null)
          : -1;
      await typeIn(tester, e, '// top\n');
      expect(marked(tester), 7);
      if (onNewEngine) {
        // Before the pause the marks follow the edit (spec L2): each one
        // a line further down, none on the line typed.
        final column = tester
            .widget<CodeText>(editableCode)
            .gutters
            .whereType<ChangeMarkColumn>()
            .single;
        expect(column.cellAt(0), isNull);
        expect(column.cellAt(firstBefore + 1), isNotNull);
        expect(
          column.cellAt(firstBefore + 1),
          same(editorCells(tester)[firstBefore]),
        );
      }
      await tester.pump(Waits.typing);
      await tester.pump();
      expect(marked(tester), 8);
      expect(e.unsaved, isTrue);
      if (onNewEngine) {
        // Each cell is its line's: the first is the line typed.
        expect(editorCells(tester).first?.bar?.kind, MarkKind.added);
      } else {
        // Each on its line: the numbers' own rows.
        final top = tester
            .getTopLeft(
              find
                  .descendant(
                    of: find.byType(SourceEditor),
                    matching: find.byType(ChangeMark),
                  )
                  .first,
            )
            .dy;
        final numbers = tester
            .getTopLeft(find.byType(DefaultCodeLineNumber))
            .dy;
        expect(top, closeTo(numbers + 22, 2));
      }
      expect(fake.fileDiffs, isNotEmpty);
      await endEditor(tester, d);
    }, variant: onMacEngines);

    testWidgets("its text starts where the source's does", (tester) async {
      final (d, fake) = await openEditorWith(tester);
      await tester.pumpAndSettle();
      if (onNewEngine) {
        // The code view is one widget in both modes: the file's text
        // starts where it does once the file shows read-only.
        final editing = sumiController(tester).globalRectOfLines(0, 0)!;
        fake.sendWatch(
          'main.go',
          fake.fileNow('main.go')
            ..editable = false
            ..readOnly = true,
        );
        await tester.pumpAndSettle();
        expect(chatC(d).edits, isEmpty);
        final shown = shownController(tester).globalRectOfLines(0, 0)!;
        expect(shown.left, editing.left);
        await endEditor(tester, d);
        return;
      }
      // re_editor's: 14 after the numbers, as SourceView's.
      final editor = tester.widget<CodeEditor>(find.byType(CodeEditor));
      final numbers = tester.getTopRight(find.byType(DefaultCodeLineNumber));
      final marks = find.ancestor(
        of: find.byType(DefaultCodeLineNumber),
        matching: find.byType(Stack),
      );
      final gutter = tester.getTopRight(marks.first);
      expect(gutter.dx - numbers.dx, markGap + markBar);
      expect(gutter.dx - numbers.dx + (editor.padding! as EdgeInsets).left, 14);
      await endEditor(tester, d);
    }, variant: onMacEngines);
  });
}

/// The editor on `main.go` as [changeShown], its last commit's text
/// [changeBase].
Future<(Daemon, FakeDaemon)> openEditorWith(WidgetTester tester) => openEditor(
  tester,
  {'main.go': utf8.encode(changeShown)},
  width: 1200,
  fileDiffs: {
    '/Users/me/nushi/main.go': FileChange(
      path: 'main.go',
      status: 'modified',
      oldText: changeBase,
    ),
  },
);
