import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/src/change/change_log.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _lane = 'lane (b)';

ChangeSet _one(Random r, CodeDocument doc) {
  final text = doc.text;
  final a = resolveOffset(text, r.nextInt(1 << 20));
  final b = resolveOffset(text, r.nextInt(1 << 20));
  const inserts = ['', 'q', 'w\ne', '\n', '漢'];
  return ChangeSet([
    Change(min(a, b), max(a, b), inserts[r.nextInt(inserts.length)]),
  ], doc.length);
}

void main() {
  setUp(CoreStats.reset);

  // CH3.
  test('mapping is monotonic and lands at edges', skip: _lane, () {
    final doc = CodeDocument.fromRaw('abcdef\nghij');
    final set = ChangeSet(const [Change(2, 5, 'XY')], doc.length);
    expect(set.mapPos(3), 2);
    expect(set.mapPos(3, assoc: Assoc.after), 4);
    expect(set.mapPos(1), 1);
    expect(set.mapPos(6), 5);
    final insert = ChangeSet(const [Change(2, 2, 'Z')], doc.length);
    expect(insert.mapPos(2), 2);
    expect(insert.mapPos(2, assoc: Assoc.after), 3);
    final r = Random(3);
    for (var i = 0; i < 500; i++) {
      final d = CodeDocument.fromRaw(mixedEndings(8, seed: i));
      final s = _one(r, d);
      for (final assoc in Assoc.values) {
        var last = 0;
        for (var p = 0; p <= d.length; p++) {
          final m = s.mapPos(p, assoc: assoc);
          expect(m, greaterThanOrEqualTo(last));
          last = m;
        }
      }
    }
  });

  // CH4.
  test('line splices map untouched lines', skip: _lane, () {
    final r = Random(4);
    for (var i = 0; i < 500; i++) {
      final before = CodeDocument.fromRaw(codeLines(60));
      final set = _one(r, before);
      final after = set.apply(before);
      final splices = set.splices(before);
      expect(after.lineCount - before.lineCount, splices.delta);
      for (var l = 0; l < before.lineCount; l++) {
        final m = splices.mapLine(l);
        if (m >= 0) expect(after.lineText(m), before.lineText(l));
      }
    }
  });

  // CH6.
  test('change log composes since a version', skip: _lane, () {
    final r = Random(6);
    final log = ChangeLog(keep: 8);
    var doc = CodeDocument.fromRaw(codeLines(40));
    final docs = <int, CodeDocument>{0: doc};
    for (var v = 1; v <= 20; v++) {
      final set = _one(r, doc);
      doc = set.apply(doc);
      docs[v] = doc;
      log.add(v, set);
    }
    for (var v = 12; v <= 20; v++) {
      expect(log.since(v)!.apply(docs[v]!).sameText(doc), isTrue);
    }
    expect(log.since(20)!.isEmpty, isTrue);
    expect(log.since(5), isNull);
  });
}
