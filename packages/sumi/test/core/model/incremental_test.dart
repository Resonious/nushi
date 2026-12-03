import 'package:sumi/core.dart';
import 'package:sumi/src/display/row_index.dart';
import 'package:sumi/src/display/wrap_metrics.dart';
import 'package:sumi/src/fold/scan.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

import 'driver.dart';

void main() {
  setUp(() {
    CoreStats.reset();
    debugDefaultExecutor = SyncExecutor();
  });

  // TL3: the model's incremental state equals a rebuild after each op:
  // the line index, the rows line by line, and the fold ranges. Between
  // scans the ranges are the last scan's, each carried by line through
  // every splice since and dropped once a splice meets its lines or the
  // line after (A.8.5); a rescan every ten ops, outside a composition,
  // must equal a fresh scan.
  test('incremental equals from scratch', () {
    for (var seed = 1; seed <= 20; seed++) {
      final d = Driver(codeLines(80));
      final m = d.model;
      addTearDown(m.dispose);
      var expected = <int, int>{};
      void rescan() {
        d.scan();
        expected = {
          for (var k = 0; k < m.foldRanges.length; k++)
            m.foldRanges[k].header: m.foldRanges[k].lastHidden,
        };
      }

      m.addListener((u) {
        if (u.splices.list.isNotEmpty) {
          expected = _carry(expected, u.splices);
        }
      });
      rescan();
      final list = ops(seed, 120);
      for (var i = 0; i < list.length; i++) {
        final op = list[i];
        d.apply(op);
        // The driver scans before a Fold op.
        if (op is Fold) rescan();
        final doc = m.doc;
        final why = 'seed $seed op $i $op';
        final fresh = CodeDocument.fromRaw(doc.toRawString());
        expect(doc.sameText(fresh), isTrue, reason: why);
        for (var l = 0; l < doc.lineCount; l++) {
          expect(doc.lineStart(l), fresh.lineStart(l), reason: why);
        }

        final rows = RowIndex(doc, WrapMetrics.unmeasured)
          ..applyFolds(FoldState.empty, m.folds);
        for (var l = 0; l < doc.lineCount; l++) {
          expect(m.rows.rowOfLine(l), rows.rowOfLine(l), reason: '$why $l');
          expect(m.rows.displayRows(l), rows.displayRows(l), reason: why);
        }
        expect(m.rows.totalRows, rows.totalRows, reason: why);

        expect(
          {
            for (var k = 0; k < m.foldRanges.length; k++)
              m.foldRanges[k].header: m.foldRanges[k].lastHidden,
          },
          expected,
          reason: why,
        );

        // A scan waits while an input method composes (B-D14): the worker
        // gets the composition as one change at its end.
        if (i % 10 == 9 && !m.isComposing) {
          rescan();
          final scan = FoldScan(
            doc,
            LanguageProfile.forLanguage(m.language),
            tabSize: m.tabSize,
          ).run();
          expect(m.foldRanges.length, scan.headers.length, reason: why);
          for (var k = 0; k < scan.headers.length; k++) {
            expect(m.foldRanges[k].header, scan.headers[k], reason: why);
            expect(m.foldRanges[k].lastHidden, scan.lastHidden[k]);
          }
          for (var l = 0; l < doc.lineCount; l++) {
            expect(m.indentColumn(l), scan.indentColumns[l], reason: why);
          }
        }
      }
    }
  });
}

/// [ranges] (header to lastHidden) through [splices] by line, without the
/// model's blocks: a range whose lines or the line after meet a splice's
/// old lines is dropped, the others shift.
Map<int, int> _carry(Map<int, int> ranges, LineSplices splices) => {
  for (final MapEntry(key: h, value: last) in ranges.entries)
    if (!splices.list.any(
      (s) => s.fromLine <= last + 1 && s.fromLine + s.oldCount - 1 >= h,
    ))
      splices.mapLine(h): splices.mapLine(last),
};
