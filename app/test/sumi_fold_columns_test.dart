import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/hover_card.dart';
import 'package:nushi/editor/blame.dart';
import 'package:nushi/editor/blame_gutter.dart';
import 'package:nushi/editor/sumi_view.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/preview/preview_find.dart' show FindSlot, FindSlotScope;
import 'package:sumi/sumi.dart';

import 'blame_cells_test.dart' show blameRun;
import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';
import 'shown_source.dart';

// A fold in the code view with every column on (spec B.4.2, B.8.2,
// C.1.3): find hits, change marks and Blame. Each column and mark sits
// on the rows the fold leaves: the folded header's row stands for its
// hidden lines (their strongest change mark, a hit's chip fill), a Blame
// run whose first line is hidden names itself on its first shown row,
// and nothing is drawn for a hidden line. The code view's only.

/// Go with ranges `2→7` (tally), `4→5` (its loop) and `10→11` (label)
/// (invented).
const _go =
    'package sample\n' // 0
    '\n' // 1
    'func tally(items []int) int {\n' // 2
    '\ttotal := 0\n' // 3
    '\tfor _, item := range items {\n' // 4
    '\t\ttotal += item * 2\n' // 5
    '\t}\n' // 6
    '\treturn total\n' // 7
    '}\n' // 8
    '\n' // 9
    'func label() string {\n' // 10
    '\treturn "items"\n' // 11
    '}\n'; // 12

/// The last commit's text: lines 5 and 11 differ.
final String _base = _go
    .replaceFirst('item * 2', 'item')
    .replaceFirst('"items"', '"item"');

/// Three Blame runs: lines 0 to 3, 4 to 8 (its first line inside
/// tally's fold, its last the closer) and 9 to 12.
final _blamed = Blamed([
  blameRun(1, 4, 'feedface' * 5, 'Ada Example', const Duration(days: 9), 'A'),
  blameRun(5, 5, 'facade00' * 5, 'Bo Example', const Duration(days: 3), 'B'),
  blameRun(10, 4, 'decade00' * 5, 'Cy Example', const Duration(days: 1), 'C'),
], _go);

/// The code view of [_go] with marks, Blame and its find bar open on
/// `item` (the current match on line 2), its ranges scanned.
Future<CodeTextController> _view(WidgetTester tester) async {
  final slot = FindSlot();
  await tester.pumpWidget(
    themed(
      FindSlotScope(
        slot: slot,
        child: SizedBox(
          width: 900,
          height: 400,
          child: CodeTextView(
            _go,
            path: '/work/sample/tally.go',
            base: _base,
            blame: BlameShown(_blamed, onOpen: (_) {}),
          ),
        ),
      ),
    ),
  );
  await flushWork(tester);
  await tester.pumpAndSettle();
  slot.view!
    ..open()
    ..query = 'item';
  await tester.pumpAndSettle();
  final c = shownController(tester);
  expect(c.foldRanges.startingAt(2)?.lastHidden, 7);
  return c;
}

/// The lines whose first row's top is [y], among [lines].
List<int> _linesAt(CodeTextController c, double y, Iterable<int> lines) => [
  for (final l in lines)
    if (c.globalRectOfLines(l, l)?.top == y) l,
];

/// The lines the widgets [f] finds sit on, top to bottom: each by the
/// shown line whose row's top is the widget's.
List<int> _rowsOf(
  WidgetTester tester,
  CodeTextController c,
  Finder f,
  Iterable<int> shown,
) => [
  for (final e in f.evaluate())
    ..._linesAt(c, tester.getTopLeft(find.byWidget(e.widget)).dy, shown),
];

Finder get _marks => find.descendant(
  of: find.byType(CodeText),
  matching: find.byType(HoverCard),
);

Finder get _entries => find.descendant(
  of: find.byType(CodeText),
  matching: find.byType(BlameEntry),
);

void main() {
  setUpAll(loadFonts);

  testWidgets('a fold with find, change marks and Blame on: every column '
      'sits on the rows it leaves', (tester) async {
    if (!codeTextReadOnly) return;
    final c = await _view(tester);
    final all = [for (var l = 0; l < 13; l++) l];

    // Open: the marks on lines 5 and 11, the runs named on 0, 4 and 9.
    expect(_rowsOf(tester, c, _marks, all), [5, 11]);
    expect(_rowsOf(tester, c, _entries, all), [0, 4, 9]);
    final header = c.globalRectOfLines(2, 2)!;

    expect(c.fold(2), isTrue);
    await tester.pumpAndSettle();
    final shown = [0, 1, 2, 8, 9, 10, 11, 12];
    // The rows: the header holds, the closer right under it.
    expect(c.globalRectOfLines(2, 2), header);
    expect(c.globalRectOfLines(8, 8)!.top, header.bottom);
    expect(_linesAt(c, header.top, all), [2], reason: 'one line a row');
    // Change marks: the header's row has its hidden line's change, line
    // 11 its own; none is left on a hidden line's place.
    expect(_rowsOf(tester, c, _marks, shown), [2, 11]);
    expect(_marks, findsNWidgets(2));
    // Blame: run B, its first line hidden, is named on its first shown
    // row (the closer); A and C where they were.
    expect(_rowsOf(tester, c, _entries, shown), [0, 8, 9]);
    expect(_entries, findsNWidgets(3));
    // Find: the marks the chip asks for its fill (B.8.2) have the hits
    // inside the fold, and none on the closer's row below it; the chip's
    // paint in that fill is the package's (`view/fold_view_test.dart`).
    final marks = tester.widget<CodeText>(find.byType(CodeText)).marks.single;
    final hidden = c.folds.at(2)!;
    expect(
      marks.anyIn(hidden.header + 1, hidden.lastHidden, MarkRole.hit),
      isTrue,
    );
    expect(marks.anyIn(8, 9, MarkRole.hit), isFalse);

    // Unfolded, every column is back on its own line.
    expect(c.unfold(2), isTrue);
    await tester.pumpAndSettle();
    expect(_rowsOf(tester, c, _marks, all), [5, 11]);
    expect(_rowsOf(tester, c, _entries, all), [0, 4, 9]);
  });

  // The inner fold inside a folded outer one: the outer's row still
  // stands for all of it, and each find step onto a hidden hit opens
  // the folds hiding it, and only those.
  testWidgets('nested folds, then the current match steps inside them', (
    tester,
  ) async {
    if (!codeTextReadOnly) return;
    final c = await _view(tester);
    c
      ..fold(4)
      ..fold(2);
    await tester.pumpAndSettle();
    final shown = [0, 1, 2, 8, 9, 10, 11, 12];
    expect(_rowsOf(tester, c, _marks, shown), [2, 11]);
    expect(_rowsOf(tester, c, _entries, shown), [0, 8, 9]);
    // The current match is on line 2's "items"; the next is line 4's
    // "item", on the inner fold's header: the outer fold opens, the
    // inner stays; two steps on, line 5's opens it too.
    final f =
        tester
              .element(find.byType(CodeText))
              .findAncestorWidgetOfExactType<FindSlotScope>()!
              .slot
              .view!
          ..step(1);
    await tester.pumpAndSettle();
    expect(c.folds.at(2), isNull, reason: 'the outer opens for the match');
    expect(c.folds.at(4), isNotNull, reason: 'the match is on its header');
    final open = [0, 1, 2, 3, 4, 6, 7, 8, 9, 10, 11, 12];
    expect(_rowsOf(tester, c, _marks, open), [4, 11]);
    expect(_rowsOf(tester, c, _entries, open), [0, 4, 9]);
    f
      ..step(1)
      ..step(1);
    await tester.pumpAndSettle();
    expect(c.folds.isEmpty, isTrue, reason: 'line 5 shows');
    final all = [for (var l = 0; l < 13; l++) l];
    expect(_rowsOf(tester, c, _marks, all), [5, 11]);
    expect(_rowsOf(tester, c, _entries, all), [0, 4, 9]);
  });
}
