import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/editing.dart';
import '../../support/widget/fakes.dart';
import '../../support/widget/keys.dart';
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

  group('S4 typing', () {
    // K6: 1,000 characters typed in a 300,000-line editable file join
    // nothing; a keystroke builds at most 2 paragraphs, and writes the row
    // index only when it changes the line's rows (1 + 2b).
    testWidgets('one key', (t) async {
      final c = await pumpEditable(t, codeLines(300000), caret: 40);
      for (var i = 0; i < 1000; i++) {
        final built = CodeTextStats.paragraphsBuilt;
        final writes = CoreStats.indexWrites;
        await typeText(t, i.isEven ? 'a' : 'b');
        expect(CoreStats.unitsJoined, 0, reason: 'key $i');
        expect(CodeTextStats.paragraphsBuilt - built, lessThanOrEqualTo(2));
        expect(CoreStats.indexWrites - writes, lessThanOrEqualTo(1 + 2 * _b));
      }
      expect(c.document.lineLength(c.document.lineAt(40)), greaterThan(1000));
    });

    // K6, D2: the clean check compares leaves only on a key that brings
    // the length back to the saved one, and then within 2 × (depth + 2)
    // leaves; a key that leaves the length elsewhere compares none. Also
    // after a paste and its undo, which leave the tree another shape than
    // the saved snapshot's.
    testWidgets('the clean check per key', (t) async {
      final board = fakeClipboard(t);
      final c = await pumpEditable(t, codeLines(300000), caret: 40);
      final bound = 2 * (c.document.depth + 2);
      var phase = 'before the paste';
      Future<void> keys(int count) async {
        for (var i = 0; i < count; i++) {
          final visits = CoreStats.leafVisits;
          if (i.isEven) {
            await typeText(t, 'x');
          } else {
            await press(t, LogicalKeyboardKey.backspace);
          }
          expect(c.clean.value, i.isOdd, reason: 'key $i');
          final compared = CoreStats.leafVisits - visits;
          // The first compare after the undo may read the leaves of the
          // one branch the edit rebalanced, both sides (2 × 32); every
          // later one shares the tree the found-equal document left.
          final first = i == 1 && phase != 'before the paste';
          expect(
            compared,
            i.isEven ? 0 : lessThanOrEqualTo(first ? 2 * 32 + bound : bound),
            reason: 'key $i $phase',
          );
        }
      }

      await keys(20);
      board.text = codeLines(10000);
      await c.paste();
      await t.pump();
      c.undo();
      await t.pump();
      expect(c.clean.value, isTrue);
      phase = 'after a paste and its undo';
      await keys(100);
      expect(CoreStats.unitsJoined, 0);
    });

    // B-CACHE-2, K7: Enter at line 0, 1,000 times, the view at the top:
    // each builds at most 2 paragraphs (the lines below are cache hits),
    // keeps pixels at 0, and the history stays under 32 MiB.
    testWidgets('enter at the top', (t) async {
      final c = await pumpEditable(t, codeLines(300000), caret: 0);
      var writes = 0;
      for (var i = 0; i < 1000; i++) {
        caretAt(c, 0);
        await t.pump();
        final built = CodeTextStats.paragraphsBuilt;
        final before = CoreStats.indexWrites;
        await enter(t);
        expect(CodeTextStats.paragraphsBuilt - built, lessThanOrEqualTo(2));
        expect(verticalOf(t).pixels, 0);
        writes += CoreStats.indexWrites - before;
      }
      expect(writes, lessThanOrEqualTo(1024288));
      expect(CoreStats.historyBytes, lessThanOrEqualTo(32 << 20));
    });

    // B-CACHE-4: each document change re-keys at most 1,500 cache entries.
    testWidgets('rekey bounded', (t) async {
      final c = await pumpEditable(t, codeLines(300000), caret: 0);
      for (var i = 0; i < 200; i++) {
        caretAt(c, i.isEven ? 0 : c.document.lineStart(30));
        await t.pump();
        final rekeys = CodeTextStats.cacheRekeys;
        await (i % 3 == 0 ? enter(t) : typeText(t, 'z'));
        expect(CodeTextStats.cacheRekeys - rekeys, lessThanOrEqualTo(1500));
      }
    });

    // B-SCROLL-9: typing at a caret in view keeps pixels; Enter at line 0
    // with the view at the top keeps them 0 (the K7 loop above).
    testWidgets('typing keeps the view', (t) async {
      final c = await pumpEditable(t, codeLines(3000));
      verticalOf(t).jumpTo(17.0 * 400);
      await t.pump();
      caretAt(c, c.document.lineStart(420));
      await t.pump();
      final pixels = verticalOf(t).pixels;
      await typeEach(t, 'typed here');
      expect(verticalOf(t).pixels, pixels);
      await enter(t);
      expect(verticalOf(t).pixels, pixels);
    });

    // K23 (S4, editable part): after Fold all, Enter typed at line 0 1,000
    // times: the K7 bounds hold and each side table stays within
    // 3 × 128 + 2b a key (2B more on a block split or merge).
    testWidgets('enter at the top after fold all', (t) async {
      final c = await pumpEditable(
        t,
        codeLines(300000),
        language: 'go',
        syntax: oneSpan,
      );
      await settleWork(t);
      c.foldAll();
      await t.pump();
      const tables = 2;
      const perKey = tables * (3 * 128 + 2 * _b);
      // FD9: the fold ranges and the fold state map their blocks locally.
      final rf = c.foldRanges.length;
      expect(rf, greaterThan(64));
      final mapBound = 2 * ((rf ~/ 64).bitLength + 2);
      var splits = 0;
      for (var i = 0; i < 1000; i++) {
        caretAt(c, 0);
        await t.pump();
        final built = CodeTextStats.paragraphsBuilt;
        final before = CoreStats.sideTableWrites;
        final rekeys = CodeTextStats.cacheRekeys;
        final mapped = CoreStats.foldBlocksMapped;
        await enter(t);
        expect(
          CoreStats.foldBlocksMapped - mapped,
          lessThanOrEqualTo(mapBound),
          reason: 'key $i',
        );
        expect(CodeTextStats.paragraphsBuilt - built, lessThanOrEqualTo(2));
        expect(CodeTextStats.cacheRekeys - rekeys, lessThanOrEqualTo(1500));
        expect(verticalOf(t).pixels, 0);
        final wrote = CoreStats.sideTableWrites - before;
        if (wrote > perKey) {
          splits++;
          expect(wrote, lessThanOrEqualTo(perKey + tables * 2 * _blocks));
        }
      }
      expect(splits, lessThanOrEqualTo(1000 ~/ 32 + 1));
      expect(c.folds.isEmpty, isFalse);
    });
  });
}
