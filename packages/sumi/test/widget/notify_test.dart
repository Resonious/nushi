import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/fakes.dart';
import '../support/widget/folds.dart';
import '../support/widget/surface.dart';

/// Counts what [c] fires: listeners and `updates`.
({int Function() listeners, int Function() updates}) _count(
  CodeTextController c,
) {
  var listeners = 0;
  var updates = 0;
  c.addListener(() => listeners++);
  c.updates.addListener(() => updates++);
  return (listeners: () => listeners, updates: () => updates);
}

void main() {
  group('B-API-8', () {
    // A transaction: `updates` gets one CodeUpdate and listeners hear it
    // once; clean flips notify `clean`.
    testWidgets('a transaction', (t) async {
      final c = testController('alpha\nbeta');
      await pumpCode(t, c);
      final n = _count(c);
      var cleanFlips = 0;
      c.clean.addListener(() => cleanFlips++);
      c.selection = CodeSelection.caret(3);
      expect((n.listeners(), n.updates()), (1, 1));
      expect(c.updates.value!.selectionChanged, isTrue);
      c.replaceAll('alpha\nbeta\ngamma');
      expect((n.listeners(), n.updates()), (2, 2));
      expect(c.updates.value!.docChanged, isTrue);
      // A re-read changes the text from the saved one until the host
      // marks it saved (C4, D5): `clean` flips each time, and only it.
      expect(cleanFlips, 1);
      c.markSaved(c.document);
      expect(cleanFlips, 2);
      expect((n.listeners(), n.updates()), (2, 2));
    });

    // A setting: listeners only.
    // Editable is desktop only, so the web skips it.
    testWidgets('a setting', skip: kIsWeb, (t) async {
      final c = testController('alpha', readOnly: false);
      await pumpCode(t, c);
      final n = _count(c);
      c
        ..readOnly = true
        ..tabSize = 8
        ..indent = const IndentUnit.spaces(2)
        ..language = 'go'
        ..syntax = oneSpan
        ..foldSources = const [];
      expect(n.listeners(), 6);
      expect(n.updates(), 0);
    });

    // Highlight, cell and indent-column results notify nobody.
    testWidgets('highlight results', (t) async {
      final c = testController(codeLines(200), language: 'go', syntax: oneSpan);
      await pumpCode(t, c);
      final n = _count(c);
      await settleWork(t);
      expect(highlightsOf(c).spansAt(0, 0), isNotNull);
      expect((n.listeners(), n.updates()), (0, 0));
    });

    // B-API-12: syntax set later colours the text with no second full
    // text sent.
    testWidgets('syntax set later', (t) async {
      final c = testController(codeLines(200), language: 'go');
      await pumpCode(t, c);
      await settleWork(t);
      expect(highlightsOf(c).spansAt(0, 0), isNull);
      c.syntax = oneSpan;
      await settleWork(t);
      expect(highlightsOf(c).spansAt(0, 0), isNotNull);
      expect(CoreStats.workerFullTexts, 1);
    });
  });

  group('B-API-8 (S3)', () {
    // A fold change (a fold, Fold all, Unfold all): `updates` gets an
    // update with empty changes and `foldsChanged`, listeners hear it
    // once, and `foldRangesListenable` is silent.
    testWidgets('a fold change', (t) async {
      final c = await pumpScanned(t, goFolds);
      final n = _count(c);
      var ranges = 0;
      c.foldRangesListenable.addListener(() => ranges++);
      for (final (i, act) in <void Function()>[
        () => c.fold(2),
        c.foldAll,
        c.unfoldAll,
      ].indexed) {
        act();
        expect((n.listeners(), n.updates()), (i + 1, i + 1));
        final u = c.updates.value!;
        expect((u.foldsChanged, u.docChanged), (true, false));
      }
      expect(ranges, 0);
    });

    // What a fold command would do, for a host's enabled rows: Fold
    // only inside an unfolded range, Unfold only on a fold's row, Fold
    // all only while a range is left unfolded.
    testWidgets('what a fold command can do', (t) async {
      final c = await pumpScanned(t, goFolds);
      expect(
        (c.canFold(0), c.canFold(3), c.canUnfold(2)),
        (false, true, false),
      );
      expect(c.canFoldAll, isTrue);
      c.fold(2);
      expect(
        (c.canFold(2), c.canUnfold(2), c.canUnfold(0)),
        (false, true, false),
      );
      expect(c.canFoldAll, isTrue);
      c.foldAll();
      expect(c.canFoldAll, isFalse);
      expect(c.canFold(9), isFalse, reason: 'its range is folded');
      c.unfoldAll();
      expect((c.canFoldAll, c.canUnfold(8)), (true, false));
    });

    // A scan landing that changes no fold: `foldRangesListenable` once,
    // nothing else.
    testWidgets('a fold scan landing', (t) async {
      final c = await pumpScanned(t, goFolds);
      c.replaceAll('$goFolds\nfunc more() {\n\tmore()\n}');
      final n = _count(c);
      var ranges = 0;
      c.foldRangesListenable.addListener(() => ranges++);
      await t.pump(const Duration(milliseconds: 300));
      await settleWork(t);
      expect(ranges, 1);
      expect((n.listeners(), n.updates()), (0, 0));
      expect(c.foldRanges.startingAt(12), isNotNull);
    });

    // A scan landing whose check opens a fold (its header starts no
    // range now): `updates` with `foldsChanged`, listeners once, and the
    // ranges once.
    testWidgets('a fold scan landing that opens a fold', (t) async {
      final c = await pumpScanned(t, goFolds);
      c
        ..fold(8)
        ..replaceAll(goFolds.replaceFirst('func writer() {', '// writer'));
      expect(c.folds.isEmpty, isFalse, reason: 'kept until the scan');
      final n = _count(c);
      var ranges = 0;
      c.foldRangesListenable.addListener(() => ranges++);
      await t.pump(const Duration(milliseconds: 300));
      await settleWork(t);
      expect(c.folds.isEmpty, isTrue);
      expect((n.listeners(), n.updates()), (1, 1));
      expect(c.updates.value!.foldsChanged, isTrue);
      expect(ranges, 1);
    });
  });

  group('B-API-9', () {
    // Kept folds given to the constructor, or to restoreFolds right
    // after it, are the folds once the first scan lands.
    testWidgets('kept folds before the scan', (t) async {
      final first = await pumpScanned(t, goFolds);
      first
        ..fold(2)
        ..fold(8);
      final kept = first.keptFolds;
      expect(kept, hasLength(2));

      final byConstructor = testController(
        goFolds,
        language: 'go',
        folds: kept,
      );
      final byRestore = testController(goFolds, language: 'go')
        ..restoreFolds(kept);
      for (final c in [byConstructor, byRestore]) {
        expect(c.folds.blocks, isEmpty, reason: 'held for the scan');
      }
      testExecutor.flush();
      for (final c in [byConstructor, byRestore]) {
        expect([for (final b in c.folds.blocks) b.header], [2, 8]);
        expect(c.keptFolds, kept);
      }
    });
  });
}
