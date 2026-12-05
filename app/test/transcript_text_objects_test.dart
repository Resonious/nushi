import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';
import 'package:nushi/transcript/vim/transcript_text_objects.dart';

import 'flat_texts.dart';

void main() {
  group('text objects', () {
    final t = FlatTexts([
      ['The cache  is warm.', 'Next block.'],
    ]);

    test('iw is the word, or the blanks', () {
      expect(innerWord(t, at(0, 6)), (from: at(0, 4), to: at(0, 8)));
      expect(innerWord(t, at(0, 9)), (from: at(0, 9), to: at(0, 10)));
      expect(innerWord(t, at(0, 18)), (from: at(0, 18), to: at(0, 18)));
    });

    test('aw takes the blanks after, else those before', () {
      expect(aWord(t, at(0, 6)), (from: at(0, 4), to: at(0, 10)));
      expect(aWord(t, at(0, 15)), (from: at(0, 13), to: at(0, 17)));
      expect(aWord(t, at(0, 9)), (from: at(0, 9), to: at(0, 12)));
    });

    test('ip and ap are the block', () {
      expect(block(t, at(0, 3)), (from: at(0, 0), to: at(0, 18)));
      expect(block(t, at(0, 22)), (from: at(0, 20), to: at(0, 30)));
    });
  });

  Span? i(Texts t, Spot s, String key) => textObject(t, s, key, inner: true);
  Span? a(Texts t, Spot s, String key) => textObject(t, s, key, inner: false);
  Span span(int from, int to) => (from: at(0, from), to: at(0, to));

  test('iW and aW take a run of anything but blanks; iw stops at '
      'punctuation', () {
    final t = FlatTexts([
      ['see foo.bar(x) now'],
    ]);
    expect(i(t, at(0, 8), 'W'), span(4, 13));
    expect(a(t, at(0, 8), 'W'), span(4, 14));
    expect(i(t, at(0, 8), 'w'), span(8, 10));
  });

  group('quotes', () {
    final t = FlatTexts([
      ['say "hi there" and "bye" now'],
    ]);

    test('inside a pair, on either quote, or before any: that pair', () {
      for (final o in [7, 4, 13, 0]) {
        expect(i(t, at(0, o), '"'), span(5, 12), reason: '$o');
      }
      expect(a(t, at(0, 7), '"'), span(4, 14));
    });

    test('between two pairs, as Vim, the quote before to the quote after; '
        'a takes the blanks after, else those before', () {
      expect(i(t, at(0, 16), '"'), span(14, 18));
      expect(a(t, at(0, 16), '"'), span(13, 19));
      expect(i(t, at(0, 26), '"'), isNull, reason: 'none after');
      final tight = FlatTexts([
        ['x "a",y'],
      ]);
      expect(a(tight, at(0, 3), '"'), span(1, 4));
    });

    test('an empty pair has no inside; an escaped quote is text; a lone '
        'quote, or one on another line, is no pair', () {
      final t = FlatTexts([
        ['a "" b', r'"a\"b"', 'one ` two', "'a", "b'"],
      ]);
      expect(i(t, at(0, 3), '"'), isNull);
      expect(a(t, at(0, 3), '"'), span(2, 4));
      expect(i(t, at(0, 8), '"'), span(8, 11));
      expect(i(t, at(0, 14), '`'), isNull);
      expect(i(t, at(0, 25), "'"), isNull);
    });
  });

  group('brackets', () {
    final t = FlatTexts([
      ['f(a, (b), c)'],
    ]);

    test('the pair round the cursor, nested ones counted; on a bracket, '
        'its own pair; ) is (', () {
      expect(i(t, at(0, 2), '('), span(2, 10));
      expect(a(t, at(0, 2), '('), span(1, 11));
      expect(i(t, at(0, 9), ')'), span(2, 10));
      for (final o in [6, 5, 7]) {
        expect(i(t, at(0, o), '('), span(6, 6), reason: '$o');
      }
    });

    test('with none round it, the first pair after it on its line', () {
      final later = FlatTexts([
        ['call x(y) now', 'z(w)'],
      ]);
      expect(i(later, at(0, 0), '('), span(7, 7));
      expect(i(later, at(0, 10), '('), isNull);
    });

    test('a pair spans lines and paragraphs of one entry; i leaves the '
        'line breaks inside a block on its own lines', () {
      final code = FlatTexts([
        ['if x {\n  a = 1\n}'],
      ]);
      expect(i(code, at(0, 9), '{'), span(7, 13));
      expect(a(code, at(0, 9), '}'), span(5, 15));
      final parts = FlatTexts([
        ['(one', 'two)'],
      ]);
      expect(i(parts, at(0, 6), '('), span(1, 7));
    });

    test('no pair across entries, none empty inside, none unclosed', () {
      final apart = FlatTexts([
        ['(a'],
        ['b)'],
      ]);
      expect(i(apart, at(1, 0), '('), isNull);
      final t = FlatTexts([
        ['() a [ b <c>'],
      ]);
      expect(i(t, at(0, 0), '('), isNull);
      expect(a(t, at(0, 0), '('), span(0, 1));
      expect(i(t, at(0, 7), '['), isNull);
      expect(i(t, at(0, 10), '>'), span(10, 10));
    });
  });

  test('a key that names no object is none; p is the block', () {
    final t = FlatTexts([
      ['One block.', 'Two.'],
    ]);
    expect(i(t, at(0, 2), 'x'), isNull);
    expect(a(t, at(0, 2), 'p'), span(0, 9));
  });

  test('a text object reads its entry alone', () {
    final many = FlatTexts([
      for (var n = 0; n < 5; n++) ['Entry "$n" (with) words.'],
    ]);
    for (final key in ['w', 'W', 'p', '"', '(', '[']) {
      i(many, at(2, 8), key);
      a(many, at(2, 8), key);
    }
    expect(many.read, {2});
  });
}
