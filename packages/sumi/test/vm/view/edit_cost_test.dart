import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/fakes.dart';
import '../../support/widget/surface.dart';

/// b at the floor for 300,000 lines, and B ≤ n / 32 (C.5).
const int _b = 14;
const int _blocks = 300000 ~/ 32;

void main() {
  group('K23', () {
    // K23 (S2 part): after Fold all with spans loaded, a line inserted at
    // line 0 1,000 times writes each side table (the indent columns and
    // the span table the scheduler registers) within 3 × 128 + 2b a key,
    // plus 2B on a key that splits or merges a block; the folds map within
    // FD9 and the view's cache re-keys at most 1,500 entries a key.
    testWidgets('spans after fold all', (t) async {
      final c = testController(
        codeLines(300000),
        readOnly: false,
        language: 'go',
        syntax: oneSpan,
      );
      await pumpCode(t, c);
      await settleWork(t);
      final model = modelOf(c)..scanFolds();
      await settleWork(t);
      c.foldAll();
      expect(highlightsOf(c).spansAt(0, 0), isNotNull);
      const tables = 2;
      const perKey = tables * (3 * 128 + 2 * _b);
      // FD9: the fold ranges and the fold state map their blocks locally.
      final rf = c.foldRanges.length;
      expect(rf, greaterThan(64));
      final mapBound = 2 * ((rf ~/ 64).bitLength + 2);
      var splits = 0;
      var rekeys = 0;
      for (var i = 0; i < 1000; i++) {
        final before = CoreStats.sideTableWrites;
        final rekeysBefore = CodeTextStats.cacheRekeys;
        final mappedBefore = CoreStats.foldBlocksMapped;
        model.run((s) => insertText(s, 'line $i\n'));
        final rekeyed = CodeTextStats.cacheRekeys - rekeysBefore;
        expect(rekeyed, lessThanOrEqualTo(1500));
        rekeys += rekeyed;
        expect(
          CoreStats.foldBlocksMapped - mappedBefore,
          lessThanOrEqualTo(mapBound),
        );
        final wrote = CoreStats.sideTableWrites - before;
        if (wrote > perKey) {
          splits++;
          expect(wrote, lessThanOrEqualTo(perKey + tables * 2 * _blocks));
        }
        c.selection = CodeSelection.caret(0);
      }
      expect(splits, lessThanOrEqualTo(1000 ~/ 32 + 1));
      // The view's cache held lines below the insertions and re-keyed.
      expect(rekeys, greaterThan(0));
    });

    // K23 (S3, read-only part): the same 1,000 lines at the top arriving
    // as re-reads of a read-only view (`replaceAll`) after Fold all: each
    // side table within 3 × 128 + 2b a re-read (2B more on a block split
    // or merge), the folds mapped within FD9, the cache re-keyed at most
    // 1,500 entries a re-read.
    testWidgets('read-only re-reads after fold all', (t) async {
      var raw = codeLines(300000);
      final c = testController(raw, language: 'go', syntax: oneSpan);
      await pumpCode(t, c);
      await settleWork(t);
      c.foldAll();
      await t.pump();
      expect(c.folds.isEmpty, isFalse);
      const tables = 2;
      const perKey = tables * (3 * 128 + 2 * _b);
      final rf = c.foldRanges.length;
      expect(rf, greaterThan(64));
      final mapBound = 2 * ((rf ~/ 64).bitLength + 2);
      var splits = 0;
      for (var i = 0; i < 1000; i++) {
        final before = CoreStats.sideTableWrites;
        final rekeysBefore = CodeTextStats.cacheRekeys;
        final mappedBefore = CoreStats.foldBlocksMapped;
        raw = 'line $i\n$raw';
        c.replaceAll(raw);
        await t.pump();
        expect(
          CodeTextStats.cacheRekeys - rekeysBefore,
          lessThanOrEqualTo(1500),
        );
        expect(
          CoreStats.foldBlocksMapped - mappedBefore,
          lessThanOrEqualTo(mapBound),
        );
        final wrote = CoreStats.sideTableWrites - before;
        if (wrote > perKey) {
          splits++;
          expect(wrote, lessThanOrEqualTo(perKey + tables * 2 * _blocks));
        }
      }
      expect(splits, lessThanOrEqualTo(1000 ~/ 32 + 1));
      expect(c.folds.isEmpty, isFalse, reason: 'a re-read keeps them');
    });
  });
}
