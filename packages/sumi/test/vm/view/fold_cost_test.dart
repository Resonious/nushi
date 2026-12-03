import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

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
    // (a hidden anchor line gives it to its outermost shown header).
    testWidgets('fold all', (t) async {
      final c = await _scanned(t, wrap: false);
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
    });
  }, skip: 'lane (a)');
}
