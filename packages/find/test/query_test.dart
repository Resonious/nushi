import 'package:find/find.dart';
import 'package:test/test.dart';

List<(int, int)> _hits(String typed, String text) =>
    Query(typed).hitsIn(text).toList();

void main() {
  test('finds the text as typed, case aside, one after another', () {
    expect(_hits('tree', 'Tree, TREE and a treetop'), [
      (0, 4),
      (6, 10),
      (17, 21),
    ]);
    expect(_hits('aa', 'aaaaa'), [(0, 2), (2, 4)]);
    expect(_hits('needle', 'hay'), isEmpty);
  });

  test('an empty query has no hits, and an empty text none', () {
    expect(Query('').isEmpty, isTrue);
    expect(_hits('', 'anything'), isEmpty);
    expect(Query('a').isEmpty, isFalse);
    expect(_hits('a', ''), isEmpty);
  });

  test("what a regular expression means is found as it's typed", () {
    const text = r'a.b a+b (x) [y] {z} ^$ a|b \d ? * / - ,';
    for (final typed in [
      '.',
      '+',
      '(x)',
      '[y]',
      '{z}',
      r'^$',
      '|',
      r'\d',
      '?',
      '*',
      '/',
      '-',
    ]) {
      final hits = _hits(typed, text);
      expect(hits, isNotEmpty, reason: typed);
      for (final (s, e) in hits) {
        expect(text.substring(s, e), typed);
      }
    }
    expect(_hits('.', 'abc'), isEmpty);
  });

  test("offsets are the text's own UTF-16 code units, whatever lowering "
      'would do to its length', () {
    // The dotted capital I lowers to two code units; the hits after it
    // are still where the text has them.
    const text = '\u0130\u0130 Needle and \u{1F600} needle';
    final hits = _hits('NEEDLE', text);
    expect(hits, [(3, 9), (17, 23)]);
    for (final (s, e) in hits) {
      expect(text.substring(s, e).toLowerCase(), 'needle');
    }
  });

  test('two queries of the same text are equal', () {
    expect(Query('ab'), Query('ab'));
    expect(Query('ab').hashCode, Query('ab').hashCode);
    expect(Query('ab'), isNot(Query('AB')));
  });
}
