import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _lane = 'lane (b)';

const _inserts = ['', 'a', 'bc', '\n', 'x\ny', '日本', '👩‍💻', '\n\n'];

/// One to three sorted, non-overlapping changes on [doc], their breaks
/// sometimes with explicit endings.
ChangeSet _randomSet(Random r, CodeDocument doc) {
  final text = doc.text;
  final cuts = [
    for (var i = 0; i < 2 + 2 * r.nextInt(3); i++)
      resolveOffset(text, r.nextInt(1 << 20)),
  ]..sort();
  final changes = <Change>[];
  for (var i = 0; i + 1 < cuts.length; i += 2) {
    if (changes.isNotEmpty && cuts[i] <= changes.last.to) continue;
    final insert = _inserts[r.nextInt(_inserts.length)];
    final n = '\n'.allMatches(insert).length;
    changes.add(
      Change(
        cuts[i],
        cuts[i + 1],
        insert,
        endings: r.nextBool()
            ? null
            : List.filled(n, r.nextBool() ? LineEnding.lf : LineEnding.crlf),
      ),
    );
  }
  return ChangeSet(changes, doc.length);
}

void main() {
  setUp(CoreStats.reset);

  // CH1.
  test('apply then invert is the identity, endings included', skip: _lane, () {
    final r = Random(1);
    for (var i = 0; i < 2000; i++) {
      final doc = CodeDocument.fromRaw(mixedEndings(12, seed: i));
      final set = _randomSet(r, doc);
      final after = set.apply(doc);
      expect(
        set.invert(doc).apply(after).sameText(doc),
        isTrue,
        reason: 'case $i',
      );
      expect(set.lengthAfter, after.length);
    }
  });

  // CH2.
  test('compose equals applying in turn', skip: _lane, () {
    final r = Random(2);
    for (var i = 0; i < 1000; i++) {
      final doc = CodeDocument.fromRaw(mixedEndings(10, seed: i));
      final a = _randomSet(r, doc);
      final mid = a.apply(doc);
      final b = _randomSet(r, mid);
      expect(
        a.compose(b).apply(doc).sameText(b.apply(mid)),
        isTrue,
        reason: 'case $i',
      );
    }
  });

  // CH7.
  test('rebasing a change over another', skip: _lane, () {
    final r = Random(7);
    for (var i = 0; i < 1000; i++) {
      final doc = CodeDocument.fromRaw(mixedEndings(10, seed: i));
      final x = _randomSet(r, doc);
      final e = _randomSet(r, doc);
      final rebased = x.mapOver(e);
      expect(rebased == null, x.touches(e), reason: 'case $i');
      if (rebased == null) continue;
      final eOverX = e.mapOver(x)!;
      expect(
        rebased.apply(e.apply(doc)).sameText(eOverX.apply(x.apply(doc))),
        isTrue,
        reason: 'case $i',
      );
    }
  });

  // CH8.
  test('an ending change moves nothing', skip: _lane, () {
    final doc = CodeDocument.fromRaw('one\ntwo\r\nthree');
    final set = ChangeSet([
      Change.ending(doc.lineEnd(0), LineEnding.crlf),
    ], doc.length);
    for (var p = 0; p <= doc.length; p++) {
      expect(set.mapPos(p), p);
      expect(set.mapPos(p, assoc: Assoc.after), p);
    }
    final other = ChangeSet([Change(0, doc.length, 'all')], doc.length);
    expect(set.touches(other), isFalse);
    expect(other.touches(set), isFalse);
    expect(set.splices(doc).list, isEmpty);
    final after = set.apply(doc);
    expect(after.toRawString(), 'one\r\ntwo\r\nthree');
    expect(after.text, doc.text);
  });

  // CH9.
  test('none is never inserted', skip: _lane, () {
    expect(
      () => ChangeSet(const [
        Change(0, 0, '\n', endings: [LineEnding.none]),
      ], 3),
      throwsArgumentError,
    );
    expect(() => ChangeSet(const [Change(2, 1, '')], 3), throwsArgumentError);
    expect(
      () => ChangeSet(const [Change(0, 2, ''), Change(1, 3, '')], 3),
      throwsArgumentError,
    );
    expect(() => ChangeSet(const [Change(0, 4, '')], 3), throwsArgumentError);
  });
}
