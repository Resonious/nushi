import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _lane = 'lane (a)';

const _inserts = ['a', 'xy', '\n', 'k\nl', '日本', '👩‍💻', '\t', '\n\n', ''];

/// Seeded edits applied to a document and to a plain string model, with
/// [check] run after each one.
void _run(
  int seed,
  void Function(CodeDocument doc, String model, List<LineEnding> endings) check,
) {
  final r = Random(seed);
  var model = mixedEndings(40, seed: seed);
  var doc = CodeDocument.fromRaw(model);
  model = model.replaceAll('\r\n', '\n');
  final endings = [
    for (var i = 0; i < doc.lineCount - 1; i++) doc.lineEnding(i),
  ];
  for (var i = 0; i < 300; i++) {
    final from = resolveOffset(model, r.nextInt(1 << 20));
    final to = min(model.length, from + r.nextInt(12));
    final insert = _inserts[r.nextInt(_inserts.length)];
    final ending = r.nextBool() ? LineEnding.lf : LineEnding.crlf;
    final k = '\n'.allMatches(model.substring(0, from)).length;
    final removed = '\n'.allMatches(model.substring(from, to)).length;
    final added = '\n'.allMatches(insert).length;
    endings
      ..removeRange(k, k + removed)
      ..insertAll(k, List.filled(added, ending));
    doc = doc.replace(from, to, insert, List.filled(added, ending));
    model = model.replaceRange(from, to, insert);
    check(doc, model, endings);
  }
}

void main() {
  setUp(CoreStats.reset);

  // TX2.
  test('document equals the string model', skip: _lane, () {
    for (var seed = 1; seed <= 20; seed++) {
      _run(seed, (doc, model, _) {
        final lines = model.split('\n');
        expect(doc.lineCount, lines.length);
        expect(doc.length, model.length);
        var start = 0;
        for (var l = 0; l < lines.length; l++) {
          expect(doc.lineText(l), lines[l]);
          expect(doc.lineStart(l), start);
          expect(doc.lineEnd(l), start + lines[l].length);
          for (final c in [0, lines[l].length]) {
            expect(doc.lineAt(start + c), l);
            expect(doc.posAt(start + c), CodePos(l, c));
            expect(doc.offsetAt(CodePos(l, c)), start + c);
          }
          start += lines[l].length + 1;
        }
        expect(doc.offsetAt(const CodePos(0, 1 << 20)), lines[0].length);
        final a = model.length ~/ 3;
        expect(doc.slice(a, model.length), model.substring(a));
        expect(doc.text, model);
      });
    }
  });

  // LE4.
  test('ending counts match the model', skip: _lane, () {
    for (var seed = 1; seed <= 20; seed++) {
      _run(seed, (doc, _, endings) {
        final crlf = endings.where((e) => e == LineEnding.crlf).length;
        final lf = endings.length - crlf;
        expect(doc.hasMixedEndings, crlf > 0 && lf > 0);
        final expected = endings.isEmpty
            ? LineEnding.lf
            : crlf == lf
            ? endings.first
            : (crlf > lf ? LineEnding.crlf : LineEnding.lf);
        expect(doc.dominantEnding, expected);
        for (var l = 0; l < endings.length; l++) {
          expect(doc.lineEnding(l), endings[l]);
        }
        expect(doc.lineEnding(doc.lineCount - 1), LineEnding.none);
      });
    }
  });
}
