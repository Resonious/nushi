import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _lane = 'lane (a)';

void main() {
  setUp(CoreStats.reset);

  // FN2.
  test('reader equals lineText', skip: _lane, () {
    final doc = CodeDocument.fromRaw(
      '${codeLines(5000)}\n${oneLine(20000)}\n${japanese(30000)}',
    );
    final n = doc.lineCount;
    final orders = [
      [for (var i = 0; i < n; i++) i],
      [for (var i = n - 1; i >= 0; i--) i],
      [for (var i = 0; i < n; i++) i]..shuffle(Random(3)),
    ];
    for (final order in orders) {
      final reader = doc.lineReader();
      expect(reader.lineCount, n);
      for (final l in order) {
        expect(reader.textOf(l), doc.lineText(l), reason: 'line $l');
      }
    }
  });

  // FN3.
  test('a reader keeps its snapshot', skip: _lane, () {
    final doc = CodeDocument.fromRaw(codeLines(2000));
    final reader = doc.lineReader();
    final old = doc.lineText(100);
    final at = doc.lineStart(100);
    final next = doc.replace(at, at, 'changed ', const []);
    expect(next.lineText(100), startsWith('changed '));
    expect(reader.textOf(100), old);
    expect(identical(reader.doc, doc), isTrue);
  });
}
