import 'package:characters/characters.dart';
import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

import '../model/driver.dart';

/// Seeds 1 to 200 on the VM, 1 to 20 under dart2js (A.15).
const _seeds = identical(0, 0.0) ? 20 : 200;

/// Null when [d]'s model holds TX2, SE1, HI1's agreement, LE4, LE6, FD1's
/// rule and the naive row model; else what broke.
String? _invariants(Driver d) {
  final wrong = d.mismatch();
  if (wrong != null) return wrong;
  final m = d.model;
  final doc = m.doc;
  final lines = d.oracle.text.split('\n');
  if (doc.lineCount != lines.length) return 'line count';
  for (var l = 0; l < doc.lineCount; l++) {
    if (doc.lineText(l) != lines[l]) return 'line $l text';
    final last = l == doc.lineCount - 1;
    if ((doc.lineEnding(l) == LineEnding.none) != last) return 'ending $l';
  }
  for (final end in [m.selection.primary.anchor, m.selection.primary.head]) {
    final pos = doc.posAt(end);
    final line = doc.lineText(pos.line);
    var at = 0;
    var ok = pos.column == 0;
    for (final c in line.characters) {
      at += c.length;
      if (at == pos.column) ok = true;
    }
    if (!ok) return 'selection end inside a cluster';
  }
  final head = doc.lineAt(m.selection.primary.head);
  if (m.folds.isHidden(head)) return 'caret in a fold';
  var row = 0;
  for (var l = 0; l < doc.lineCount; l++) {
    if (m.rows.rowOfLine(l) != row) return 'row of line $l';
    row += m.folds.isHidden(l) ? 0 : m.rows.displayRows(l);
  }
  if (m.rows.totalRows != row) return 'total rows';
  return null;
}

void main() {
  setUp(() {
    CoreStats.reset();
    debugDefaultExecutor = SyncExecutor();
  });

  test(
    'document, history and folds hold their invariants',
    skip: 'lane (i)',
    () {
      for (var seed = 1; seed <= _seeds; seed++) {
        List<Op> fails(List<Op> list) {
          final d = Driver(mixedEndings(10, seed: seed));
          for (final op in list) {
            d.apply(op);
            if (_invariants(d) != null) {
              d.model.dispose();
              return list;
            }
          }
          d.model.dispose();
          return const [];
        }

        final list = ops(seed, 200);
        if (fails(list).isNotEmpty) {
          final small = shrink(list, (l) => fails(l).isNotEmpty);
          fail('seed $seed fails; shrunk: ${opsLiteral(small)}');
        }
      }
    },
  );
}
