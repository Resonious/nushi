import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _lane = 'lane (h)';

const _pieces = [
  'ab', '\t', '日本', '👩‍💻', 'é', '\u0000', '\u202e', '\u200b', //
  'ｶﾞ', '\u2028', ' ', '\r', '\u0085', '\ufeff',
];

String _line(Random r, int n) =>
    [for (var i = 0; i < n; i++) _pieces[r.nextInt(_pieces.length)]].join();

void main() {
  setUp(CoreStats.reset);

  // OM1.
  test('only tabs change the length', skip: _lane, () {
    final r = Random(1);
    for (var i = 0; i < 500; i++) {
      final text = _line(r, 20);
      final d = LineDisplay.of(text, tabSize: 4);
      var extra = 0;
      for (final t in d.tabs) {
        extra += d.toDisplay(t + 1) - d.toDisplay(t) - 1;
      }
      expect(d.text.length, text.length + extra);
      if (d.tabs.isEmpty) {
        expect(d.text.length, text.length);
        for (final s in d.specials) {
          expect(d.toDisplay(s.column), s.column);
        }
      }
    }
    expect(LineDisplay.of('plain', tabSize: 4).isIdentity, isTrue);
    expect(LineDisplay.of('a\tb', tabSize: 4).isIdentity, isFalse);
  });

  // OM2, B-DISP-1.
  test('columns round-trip', skip: _lane, () {
    final r = Random(2);
    for (var i = 0; i < 1000; i++) {
      final text = _line(r, 16);
      final d = LineDisplay.of(text, tabSize: 1 + r.nextInt(8));
      var last = -1;
      for (var c = 0; c <= text.length; c++) {
        final shown = d.toDisplay(c);
        expect(shown, greaterThan(last));
        last = shown;
        expect(d.toModel(shown), c);
      }
    }
  });

  // OM3.
  test('tab stops by cells', skip: _lane, () {
    expect(LineDisplay.of('ab\tx', tabSize: 4).toDisplay(3), 4);
    expect(LineDisplay.of('\t\tx', tabSize: 4).toDisplay(2), 8);
    final kanji = LineDisplay.of('日本\tx', tabSize: 4);
    expect(kanji.text, '日本    x');
    expect(kanji.toDisplay(3), 6);
    expect(kanji.toModel(4), 2);
    expect(kanji.toModel(4, roundUp: true), 3);
  });

  // OM4.
  test('no control or bidi character reaches the paragraph', skip: _lane, () {
    final r = Random(4);
    bool hidden(int u) =>
        u < 0x20 ||
        (u >= 0x7f && u <= 0x9f) ||
        u == 0x2028 ||
        u == 0x2029 ||
        (u >= 0x202a && u <= 0x202e) ||
        (u >= 0x2066 && u <= 0x2069) ||
        u == 0x200e ||
        u == 0x200f ||
        u == 0x061c;
    for (var i = 0; i < 500; i++) {
      final d = LineDisplay.of(_line(r, 20), tabSize: 4);
      expect(d.text.codeUnits.where(hidden), isEmpty);
    }
    final bidi = LineDisplay.of('a\u202ebcd\u202cx', tabSize: 4);
    expect(bidi.text, 'a bcd x');
    expect(bidi.specials.map((s) => (s.column, s.kind)), [
      (1, SpecialKind.bidi),
      (5, SpecialKind.bidi),
    ]);
  });

  // OM5.
  test('zero-width marks only on their own', skip: _lane, () {
    expect(LineDisplay.of('👨‍👩‍👧', tabSize: 4).specials, isEmpty);
    final zw = LineDisplay.of('a\u200bb', tabSize: 4);
    expect(zw.specials.map((s) => s.kind), [SpecialKind.zeroWidth]);
    expect(zw.text, 'a\u200bb');
  });

  // OM7.
  test('chunk displays join', skip: _lane, () {
    final doc = CodeDocument.fromRaw(
      List.generate(3000, (i) => i.isEven ? 'ab\t日本' : 'x\t👩‍💻;').join(),
    );
    for (final tabSize in [2, 4, 8]) {
      final whole = LineDisplay.of(doc.lineText(0), tabSize: tabSize);
      final b = StringBuffer();
      var cells = 0;
      for (final chunk in doc.lineChunks(0)) {
        final d = LineDisplay.of(chunk, tabSize: tabSize, startCells: cells);
        b.write(d.text);
        cells = d.endCells;
      }
      expect(b.toString(), whole.text);
      expect(cells, whole.endCells);
    }
  });
}
