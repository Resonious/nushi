import 'dart:convert';
import 'dart:math';

import 'package:characters/characters.dart';
import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// About [units] units of mixed ASCII, CJK, ZWJ emoji and combining marks.
String _mixed(int units, int seed) {
  const pieces = ['ab cd;', '漢字かな', '👩‍💻', 'é', '{x}', ',', 'ｶﾞ'];
  final r = Random(seed);
  final b = StringBuffer();
  while (b.length < units) {
    b.write(pieces[r.nextInt(pieces.length)]);
  }
  return b.toString();
}

void _expectWholeChunks(CodeDocument doc, int line, String text) {
  final chunks = doc.lineChunks(line);
  expect(chunks.join(), text);
  var at = 0;
  final edges = <int>{0};
  var i = 0;
  for (final c in text.characters) {
    i += c.length;
    edges.add(i);
  }
  for (final c in chunks) {
    expect(c.length, lessThanOrEqualTo(4096));
    expect(edges, contains(at));
    at += c.length;
    expect(edges, contains(at));
  }
}

void main() {
  setUp(CoreStats.reset);

  // TX6.
  test('long lines chunk at clusters', () {
    final line = _mixed(2000000, 1);
    final doc = CodeDocument.fromRaw('head\n$line\ntail');
    expect(doc.isLongLine(1), isTrue);
    expect(doc.isLongLine(0), isFalse);
    expect(doc.lineLength(1), line.length);
    _expectWholeChunks(doc, 1, line);
    final at = doc.lineStart(1) + 1000000;
    final edited = doc.replace(at, at, '👩‍💻', const []);
    _expectWholeChunks(edited, 1, edited.lineText(1));
  });

  // B-LONG-3.
  test('chunks are whole', () {
    final b = StringBuffer('[');
    var i = 0;
    while (b.length < 1000000) {
      b.write('{"id":$i,"名前":"値$i","e":"🇯🇵👩‍💻"},');
      i++;
    }
    b.write(']');
    final doc = CodeDocument.fromRaw(b.toString());
    for (final chunk in doc.lineChunks(0)) {
      final bytes = utf8.encode(chunk);
      expect(const Utf8Decoder().convert(bytes), chunk);
    }
  });

  test('edits across long lines keep whole chunks', () {
    for (var seed = 1; seed <= 10; seed++) {
      final r = Random(seed);
      var model =
          '${oneLine(9000)}\nab\n${'é👩‍💻x ' * 3000}\n${codeLines(200)}';
      var doc = CodeDocument.fromRaw(model);
      const inserts = ['k', '\n', 'a\nb', '👩‍💻', '́', '🇯🇵', ' ', ''];
      for (var i = 0; i < 100; i++) {
        final from = resolveOffset(model, r.nextInt(1 << 30));
        final span = r.nextBool() ? 20 : 9000;
        final to = max(from, resolveOffset(model, from + r.nextInt(span)));
        final insert = i % 10 == 0
            ? 'x' * 5000
            : inserts[r.nextInt(inserts.length)];
        final breaks = '\n'.allMatches(insert).length;
        doc = doc.replace(from, to, insert, List.filled(breaks, LineEnding.lf));
        model = model.replaceRange(from, to, insert);
        final reason = 'seed $seed, edit $i';
        expect(doc.debugShapeError(), isNull, reason: reason);
        final lines = model.split('\n');
        expect(doc.lineCount, lines.length, reason: reason);
        for (var l = 0; l < lines.length; l++) {
          expect(doc.isLongLine(l), lines[l].length > 4096, reason: reason);
          if (doc.isLongLine(l)) _expectWholeChunks(doc, l, lines[l]);
        }
        final a = r.nextInt(model.length + 1);
        final b = min(model.length, a + r.nextInt(12000));
        expect(doc.slice(a, b), model.substring(a, b), reason: reason);
      }
    }
  });
}
