import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/folds.dart';
import '../../support/widget/keys.dart';
import '../../support/widget/rows.dart';
import '../../support/widget/surface.dart';

/// b at the floor for 300,000 lines, and B ≤ n / 32 (C.5).
const int _b = 14;
const int _blocks = 300000 ~/ 32;
const int _n = 300000;

/// A view of `codeLines(300000)` with its ranges.
Future<CodeTextController> _scanned(WidgetTester t, {bool wrap = true}) async {
  final c = testController(codeLines(_n), language: 'go');
  await pumpCode(t, c, wrap: wrap);
  await settleWork(t);
  expect(c.foldRanges.length, greaterThan(1000), reason: 'the scan landed');
  return c;
}

/// The lines [folds] hide.
int _hidden(FoldState folds) =>
    [for (final o in folds.outermost) o.lastHidden - o.header]
        .fold(0, (a, b) => a + b);

void main() {
  group('K10', () {
    // K10, B-FOLD-2: folding and unfolding one header on screen builds no
    // paragraph and writes the index for its hidden lines plus 2b per
    // block they touch.
    testWidgets('toggle on screen', (t) async {
      final c = await _scanned(t);
      FoldRange? range;
      for (var i = 0; i < c.foldRanges.length; i++) {
        final r = c.foldRanges[i];
        if (r.header < 5) continue;
        if (r.header > 30) break;
        if (r.hiddenCount <= 10) {
          range = r;
          break;
        }
      }
      expect(range, isNotNull, reason: 'a short range near the top');
      final r = range!;
      final bound = r.hiddenCount + 2 * _b * (r.hiddenCount ~/ 32 + 2);
      final y = rowY(t, r.header);
      for (final fold in [true, false]) {
        CodeTextStats.reset();
        CodeText.debugDeterministicCaret = true;
        expect(c.toggleFold(r.header), isTrue);
        await t.pump();
        expect(c.folds.at(r.header) != null, fold);
        // The header and the rows in view are never shaped again (the
        // chip is painted, not part of the paragraph); a fold brings at
        // most its hidden count of lines up into the overscan, which K10's
        // `= 0` cannot cover (reported), and an unfold builds none.
        expect(
          CodeTextStats.paragraphsBuilt,
          lessThanOrEqualTo(fold ? r.hiddenCount : 0),
        );
        expect(CoreStats.indexWrites, lessThanOrEqualTo(bound));
        expect(rowY(t, r.header), y, reason: 'the header row holds');
      }
    });
  });

  group('K9', () {
    // K9, B-FOLD-3: Fold all and Unfold all on 300,000 lines write the
    // index within hidden lines + headers + 2B, shape at most R lines,
    // leave the naive total of rows, and keep the anchor row's screen y
    // (a hidden anchor line gives it to its outermost shown header);
    // wrapped and not.
    testWidgets('fold all', (t) async {
      await _foldAll(t, wrap: false);
    });

    testWidgets('fold all, wrapped', (t) async {
      await _foldAll(t, wrap: true);
    });
  });

  group('one big fold', () {
    // K4, B-SCROLL-2 with a fold: the row walk crosses a folded block in
    // one search, so a scroll frame, a caret move over the fold and a
    // toggle's layout take as many cursor steps with 300,000 lines hidden
    // as with 3,000.
    testWidgets('steps independent of the hidden count', (t) async {
      final small = await _bigFoldSteps(t, 3000);
      final big = await _bigFoldSteps(t, _n);
      expect(big, small);
      for (final steps in small.values) {
        expect(steps, lessThanOrEqualTo(4 * surfaceBudget));
      }
    });

    // K10, B-FOLD-2 with a fold of more than 64 x 128 lines: the index is
    // written for its hidden lines plus 2b a block it touches, the
    // header's row holds, and the layout steps do not grow with it.
    testWidgets('toggle of a big block', (t) async {
      final c = testController(_bigFold(_n), language: 'go');
      await pumpCode(t, c, wrap: false);
      await settleWork(t);
      const hidden = _n;
      const bound = hidden + 2 * _b * (hidden ~/ 32 + 2);
      final y = rowY(t, _header);
      for (final fold in [true, false]) {
        CoreStats.reset();
        CodeTextStats.reset();
        CodeText.debugDeterministicCaret = true;
        expect(c.toggleFold(_header), isTrue);
        await t.pump();
        expect(c.folds.at(_header) != null, fold);
        expect(CoreStats.indexWrites, lessThanOrEqualTo(bound));
        expect(CoreStats.cursorSteps, lessThanOrEqualTo(4 * surfaceBudget));
        expect(rowY(t, _header), y, reason: 'the header row holds');
      }
    });
  });

  group('fold view costs', () {
    // A caret move over folds and a hover over the fold column do no work
    // that grows with the file (B.8.4, B.8.2): 20 ↓ and 20 → after Fold
    // all, then 20 chevrons hovered, shape no line and write no row; the
    // hovers lay nothing out; the fold lookups of all of it (O(R log F) a
    // frame) grow from 3,000 to 300,000 lines by the log term only.
    testWidgets('moves and hovers after fold all', (t) async {
      final small = await _movesAndHovers(t, 3000);
      final big = await _movesAndHovers(t, _n);
      for (final run in [small, big]) {
        expect(run.shaped, lessThanOrEqualTo(surfaceBudget));
        expect(run.writes, lessThanOrEqualTo(40));
        expect(run.cycles, 0, reason: 'a hover lays out nothing');
      }
      expect(big.touched, lessThanOrEqualTo(3 * small.touched));
    });
  });
}

/// The header of [_bigFold]'s one range.
const int _header = 4;

/// Go with one function hiding [body] lines at [_header], and 200 lines
/// after it.
String _bigFold(int body) => [
  'package big',
  '',
  'var head = 1',
  '',
  'func big() {',
  for (var i = 0; i < body; i++) '\tstep($i)',
  '}',
  for (var i = 0; i < 200; i++) 'var tail$i = $i',
].join('\n');

/// Cursor steps of a scroll frame, a caret move over the fold and the
/// layouts of an unfold and a fold, with [body] lines folded unwrapped.
Future<Map<String, int>> _bigFoldSteps(WidgetTester t, int body) async {
  await t.pumpWidget(const SizedBox());
  final c = testController(_bigFold(body), language: 'go');
  await pumpFocused(t, c, wrap: false);
  await settleWork(t);
  expect(c.toggleFold(_header), isTrue);
  await t.pump();
  final steps = <String, int>{};
  Future<void> count(String name, Future<void> Function() run) async {
    CoreStats.reset();
    await run();
    steps[name] = CoreStats.cursorSteps;
  }

  await count('scroll', () async {
    verticalOf(t).jumpTo(3 * codeBox(t).geometry!.lineHeight);
    await t.pump();
  });
  caretAt(c, c.document.lineEnd(_header));
  await t.pump();
  await count('move', () => press(t, LogicalKeyboardKey.arrowDown));
  expect(c.folds.at(_header), isNotNull, reason: 'the move keeps the fold');
  await count('unfold', () async {
    c.toggleFold(_header);
    await t.pump();
  });
  await count('fold', () async {
    c.toggleFold(_header);
    await t.pump();
  });
  return steps;
}

/// Moves and hovers over a folded file (B.8.4, B.8.2): the work each
/// does, counted after Fold all on [n] lines.
Future<({int touched, int shaped, int writes, int cycles})> _movesAndHovers(
  WidgetTester t,
  int n,
) async {
  final c = testController(codeLines(n), language: 'go');
  await pumpFocused(t, c);
  await settleWork(t);
  c.foldAll();
  await t.pump();
  final p = await mouse(t);
  CodeTextStats.reset();
  CodeText.debugDeterministicCaret = true;
  for (var i = 0; i < 20; i++) {
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.arrowRight);
  }
  final cycles = CodeTextStats.layoutCycles;
  final shown = codeBox(t).rowsInView.pieces;
  for (final piece in shown.take(20)) {
    await hoverTo(t, p, chevronPoint(t, piece.line));
  }
  return (
    touched: CoreStats.foldEntriesTouched,
    shaped: CodeTextStats.linesShaped,
    writes: CoreStats.indexWrites,
    cycles: CodeTextStats.layoutCycles - cycles,
  );
}

/// K9 on `codeLines(300000)`, lines wrapped or not: Fold all, then
/// Unfold all, each within its counted bounds, the anchor held.
Future<void> _foldAll(WidgetTester t, {required bool wrap}) async {
  final c = await _scanned(t, wrap: wrap);
  final v = verticalOf(t)..jumpTo(((_n ~/ 2) * 17 + 5).toDouble());
  await t.pump();
  final rows = modelOf(c).rows;
  final top = c.place.topLine;
  final y = rowY(t, top);
  expect(v.pixels, greaterThan(0));

  CodeTextStats.reset();
  CodeText.debugDeterministicCaret = true;
  c.foldAll();
  await t.pump();
  final folds = c.folds;
  final hidden = _hidden(folds);
  final headers = folds.blocks.length;
  expect(hidden, greaterThan(_n ~/ 4));
  expect(
    CoreStats.indexWrites,
    lessThanOrEqualTo(hidden + headers + 2 * _blocks),
  );
  expect(CodeTextStats.linesShaped, lessThanOrEqualTo(surfaceBudget));
  expect(rows.totalRows, _n - hidden);
  final anchor = folds.hiding(top)?.header ?? top;
  expect(rowY(t, anchor), y);

  final top2 = c.place.topLine;
  final y2 = rowY(t, top2);
  CodeTextStats.reset();
  CodeText.debugDeterministicCaret = true;
  c.unfoldAll();
  await t.pump();
  expect(
    CoreStats.indexWrites,
    lessThanOrEqualTo(hidden + headers + 2 * _blocks),
  );
  expect(CodeTextStats.linesShaped, lessThanOrEqualTo(surfaceBudget));
  expect(rows.totalRows, _n);
  expect(rowY(t, top2), y2);
}
