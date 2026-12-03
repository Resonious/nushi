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

  // TL3: the model's incremental state equals a rebuild after each op.
  test('incremental equals from scratch', skip: 'lane (i)', () {
    for (var seed = 1; seed <= 20; seed++) {
      final d = Driver(codeLines(80));
      addTearDown(d.model.dispose);
      for (final op in ops(seed, 120)) {
        d.apply(op);
        final m = d.model..scanFolds();
        (debugDefaultExecutor! as SyncExecutor).flush();
        final doc = m.doc;
        final fresh = CodeDocument.fromRaw(doc.toRawString());
        expect(doc.sameText(fresh), isTrue);
        for (var l = 0; l < doc.lineCount; l++) {
          expect(m.doc.lineStart(l), fresh.lineStart(l));
        }
        final scan = FoldScan(
          doc,
          LanguageProfile.forLanguage(m.language),
          tabSize: m.tabSize,
        ).run();
        expect(m.foldRanges.length, scan.headers.length, reason: '$seed $op');
        for (var i = 0; i < scan.headers.length; i++) {
          expect(m.foldRanges[i].header, scan.headers[i]);
          expect(m.foldRanges[i].lastHidden, scan.lastHidden[i]);
        }
        for (var l = 0; l < doc.lineCount; l++) {
          expect(m.indentColumn(l), scan.indentColumns[l]);
        }
        final rows = RowIndex(doc, WrapMetrics.unmeasured)
          ..applyFolds(FoldState.empty, m.folds);
        expect(m.rows.totalRows, rows.totalRows);
        const words = ScriptWords();
        for (var l = 0; l < doc.lineCount; l += 7) {
          final text = doc.lineText(l);
          if (text.isEmpty) continue;
          expect(
            words.wordAt(text, text.length ~/ 2),
            words.wordAt(fresh.lineText(l), text.length ~/ 2),
          );
        }
      }
    }
  });
}
