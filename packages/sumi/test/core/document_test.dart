import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

void main() {
  setUp(CoreStats.reset);

  // TX3.
  test('only LF and CRLF break lines', () {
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
  test('tree stays balanced under random edits', () {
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
  test('an edit shares untouched leaves', () {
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

  test('toString never joins', () {
    final doc = CodeDocument.fromRaw(codeLines(1000));
    CoreStats.reset();
    expect('$doc', 'CodeDocument(lines: 1000, length: ${doc.length})');
    expect(CoreStats.unitsJoined, 0);
  });

  test('raw forms and comparisons agree with the raw text', () {
    final raw = mixedEndings(300, seed: 5);
    final doc = CodeDocument.fromRaw(raw);
    expect(doc.rawChunks().join(), raw);
    expect(doc.rawLines().join(), raw);
    expect(
      doc.rawLines(10, 12).join(),
      raw.split('\n').sublist(10, 12).map((l) => '$l\n').join(),
    );
    expect(doc.sameString(raw), isTrue);
    expect(doc.sameString(raw.replaceFirst('value', 'valuE')), isFalse);
    expect(doc.sameText(CodeDocument.fromRaw(raw)), isTrue);
    final at = doc.lineStart(200);
    final edited = doc.replace(at, at + 1, 'L', const []);
    expect(edited.sameText(doc), isFalse);
    final back = edited.replace(at, at + 1, 'l', const []);
    CoreStats.reset();
    expect(back.sameText(doc), isTrue);
    expect(CoreStats.leafVisits, 2);
    expect(CoreStats.unitsJoined, 0);
    final flip = doc.lineEnding(7) == LineEnding.lf
        ? LineEnding.crlf
        : LineEnding.lf;
    final ended = doc.withEnding(7, flip);
    expect(ended.lineEnding(7), flip);
    expect(ended.text, doc.text);
    expect(ended.sameText(doc), isFalse);
    expect(ended.withEnding(7, doc.lineEnding(7)).sameText(doc), isTrue);
  });
}
