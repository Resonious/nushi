import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

import 'fold_fixture.dart';

int _log2(int x) => (log(x + 1) / ln2).ceil();

/// The most of each counter one step took.
typedef _Most = ({int entries, int writes, int reads, int built});

void main() {
  late SyncExecutor executor;
  setUp(() {
    CoreStats.reset();
    executor = SyncExecutor();
    debugDefaultExecutor = executor;
  });

  /// A model of [f] folds with every one folded.
  CodeModel foldedAll(int f) {
    final m = CodeModel(
      foldBlocks(f),
      options: const CodeModelOptions(language: 'go'),
    );
    addTearDown(m.dispose);
    m.scanFolds();
    executor.flush();
    m.foldAll();
    expect(m.folds.blocks.length, f);
    return m;
  }

  /// The most each counter moved over [steps] calls of [step] on [m],
  /// leaving out steps that split or merged a row block (RW3's 2B).
  _Most most(CodeModel m, int steps, void Function(int) step) {
    var entries = 0;
    var writes = 0;
    var reads = 0;
    var built = 0;
    for (var i = 0; i < steps; i++) {
      final blocks = m.rows.debugBlockCount;
      CoreStats.reset();
      step(i);
      if (m.rows.debugBlockCount != blocks) continue;
      entries = max(entries, CoreStats.foldEntriesTouched);
      writes = max(writes, CoreStats.indexWrites);
      reads = max(reads, CoreStats.indexReads);
      built = max(built, CoreStats.foldBlocksBuilt);
    }
    return (entries: entries, writes: writes, reads: reads, built: built);
  }

  // Between the sizes the fold tree's and the row index's blocks gain
  // this many levels of the log (b in RW3); each level may add a node's
  // slots (at most 64 entries) to each of the few paths a step walks or
  // copies, a Fenwick node to each of the index's two trees a splice
  // writes and to the row tree a fold update writes, and two reads to
  // each index lookup.
  final extra = _log2(100000 ~/ 64) - _log2(1000 ~/ 64);

  void expectFlat(_Most small, _Most big) {
    expect(big.entries - small.entries, lessThanOrEqualTo(64 * 4 * extra));
    expect(big.writes - small.writes, lessThanOrEqualTo(4 * extra));
    expect(big.reads - small.reads, lessThanOrEqualTo(16 * 2 * extra));
    expect(big.built, small.built);
  }

  // A.9, FD9, K23: after Fold all a key does work for the lines it
  // touches and a path down each tree, not for every fold.
  test('a key after fold all does not grow with folds', () {
    _Most keys(int f) {
      final m = foldedAll(f);
      return most(m, 100, (i) {
        // Enter at the top, then a character on the last header's line.
        final last = m.doc.lineEnd(m.doc.lineCount - 3);
        final at = i.isEven ? 0 : last;
        m.dispatch(
          m.state.update(
            changes: ChangeSet([
              Change(at, at, i.isEven ? '\n' : 'x'),
            ], m.doc.length),
          ),
        );
        expect(m.folds.isHidden(m.doc.lineCount - 2), isTrue);
      });
    }

    expectFlat(keys(1000), keys(100000));
  });

  // RW5, K10: one fold toggled after Fold all costs its own lines and a
  // path down each tree, not a rebuild of every fold.
  test('a fold toggle after fold all does not grow with folds', () {
    _Most toggles(int f) {
      final m = foldedAll(f);
      final b = _log2(m.rows.debugBlockCount);
      return most(m, 40, (i) {
        // Headers spread over the file, each unfolded then folded again.
        final header = 3 * ((i ~/ 2) * (f ~/ 20));
        expect(m.toggleFold(header), isTrue);
        expect(m.folds.at(header) == null, i.isEven);
        // One hidden line, one block: RW5's bound for one fold.
        expect(CoreStats.indexWrites, lessThanOrEqualTo(1 + 2 * b));
      });
    }

    expectFlat(toggles(1000), toggles(100000));
  });
}
