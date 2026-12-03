import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _lane = 'lane (a)';

void main() {
  setUp(CoreStats.reset);

  // TX3.
  test('only LF and CRLF break lines', skip: _lane, () {
    expect(CodeDocument.fromRaw('a\rb').lineCount, 1);
    expect(CodeDocument.fromRaw('a b c\u0085d').lineCount, 1);
    final doc = CodeDocument.fromRaw('a\r\nb\nc\r');
    expect(doc.lineCount, 3);
    expect(doc.lineText(2), 'c\r');
    expect(doc.lineEnding(0), LineEnding.crlf);
    expect(doc.lineEnding(1), LineEnding.lf);
    expect(doc.lineEnding(2), LineEnding.none);
    expect(CodeDocument.fromRaw('x\n').lineCount, 2);
    expect(CodeDocument.empty.lineCount, 1);
    expect(CodeDocument.empty.length, 0);
  });

  // TX4.
  test('tree stays balanced under random edits', skip: _lane, () {
    var doc = CodeDocument.fromRaw(codeLines(300000));
    expect(doc.debugShapeError(), isNull);
    expect(doc.depth, lessThanOrEqualTo(5));
    final r = Random(4);
    for (var i = 0; i < 2000; i++) {
      final at = r.nextInt(doc.length + 1);
      final to = min(doc.length, at + r.nextInt(400));
      final insert = r.nextBool() ? 'x\n' * r.nextInt(200) : 'y';
      final breaks = '\n'.allMatches(insert).length;
      doc = doc.replace(at, to, insert, List.filled(breaks, LineEnding.lf));
      expect(doc.debugShapeError(), isNull, reason: 'edit $i');
    }
    expect(doc.depth, lessThanOrEqualTo(5));
  });

  // TX5.
  test('an edit shares untouched leaves', skip: _lane, () {
    final before = CodeDocument.fromRaw(codeLines(10000));
    final text = before.text;
    final leaves = before.debugLeaves;
    final at = before.lineStart(5000);
    final after = before.replace(at, at, 'z', const []);
    expect(before.text, text, reason: 'the old document is unchanged');
    final kept = after.debugLeaves;
    expect(kept.length, leaves.length);
    var shared = 0;
    for (var i = 0; i < leaves.length; i++) {
      if (identical(leaves[i], kept[i])) shared++;
    }
    expect(shared, leaves.length - 1);
    expect(identical(before.lineText(10), after.lineText(10)), isTrue);
  });

  test('toString never joins', skip: _lane, () {
    final doc = CodeDocument.fromRaw(codeLines(1000));
    CoreStats.reset();
    expect('$doc', 'CodeDocument(lines: 1000, length: ${doc.length})');
    expect(CoreStats.unitsJoined, 0);
  });
}
