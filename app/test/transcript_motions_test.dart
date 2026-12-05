import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';
import 'package:nushi/transcript/vim/transcript_motions.dart';

import 'flat_texts.dart';

/// Where [motion] goes from [from], again and again: each place's offset.
List<int> _offsets(
  Texts t,
  Spot Function(Texts, Spot) motion,
  Spot from,
  int times,
) {
  final out = <int>[];
  var s = from;
  for (var i = 0; i < times; i++) {
    s = motion(t, s);
    out.add(s.offset);
  }
  return out;
}

/// Where [motion] goes from [from], again and again: each place.
List<Spot> _spots(
  Texts t,
  Spot Function(Texts, Spot) motion,
  Spot from,
  int times,
) {
  final out = <Spot>[];
  var s = from;
  for (var i = 0; i < times; i++) {
    s = motion(t, s);
    out.add(s);
  }
  return out;
}

void main() {
  group('h and l', () {
    test('step whole graphemes: a ZWJ family and a flag', () {
      const text = 'a👨‍👩‍👧b🇯🇵c';
      final t = FlatTexts([
        [text],
      ]);
      const family = '👨‍👩‍👧'.length;
      const flag = '🇯🇵'.length;
      final forward = _offsets(t, right, at(0, 0), 5);
      expect(forward, [
        1,
        1 + family,
        2 + family,
        2 + family + flag,
        2 + family + flag,
      ]);
      expect(_offsets(t, left, at(0, forward.last), 5), [
        2 + family,
        1 + family,
        1,
        0,
        0,
      ]);
    });

    test('stay on their logical line', () {
      final t = FlatTexts([
        ['ab', 'cd'],
      ]);
      expect(right(t, at(0, 1)), at(0, 1));
      expect(left(t, at(0, 3)), at(0, 3));
      expect(right(t, at(0, 3)), at(0, 4));
    });
  });

  group(r'0 and $', () {
    test('go to the logical line’s ends, past trailing blanks', () {
      final t = FlatTexts([
        ['First line', '  indented words   ', 'last'],
      ]);
      const mid = 11 + 5; // inside "indented"
      expect(lineStart(t, at(0, mid)), at(0, 11));
      expect(lineEnd(t, at(0, mid)), at(0, 11 + 15));
      expect(lineEnd(t, at(0, 0)), at(0, 9));
    });

    test('are text order on a right-to-left line', () {
      const arabic = 'مرحبا بالعالم';
      final t = FlatTexts([
        ['Before', arabic],
      ]);
      expect(lineStart(t, at(0, 10)), at(0, 7));
      expect(lineEnd(t, at(0, 10)), at(0, 7 + arabic.length - 1));
    });

    test('a code block’s lines are lines of their own', () {
      final t = FlatTexts([
        ['retries = 3\ntimeout = 9'],
      ]);
      expect(lineStart(t, at(0, 15)), at(0, 12));
      expect(lineEnd(t, at(0, 2)), at(0, 10));
    });
  });

  group('w b e', () {
    final sentence = FlatTexts([
      ['The cache is warm. Tests pass.'],
    ]);

    test('e five times from the first word ends each word, then the stop', () {
      expect(_offsets(sentence, wordEnd, at(0, 0), 5), [2, 8, 11, 16, 17]);
    });

    test('w starts each word, a run of punctuation one of its own', () {
      expect(_offsets(sentence, wordForward, at(0, 0), 7), [
        4,
        10,
        13,
        17,
        19,
        25,
        29,
      ]);
      final t = FlatTexts([
        ['foo.bar(baz) --x'],
      ]);
      expect(_offsets(t, wordForward, at(0, 0), 6), [3, 4, 7, 8, 11, 13]);
    });

    test('b goes back word by word', () {
      expect(_offsets(sentence, wordBack, at(0, 29), 7), [
        25,
        19,
        17,
        13,
        10,
        4,
        0,
      ]);
      expect(wordBack(sentence, at(0, 0)), at(0, 0));
    });

    test('cross lines and entries, past entries with no text', () {
      final t = FlatTexts([
        ['last words', 'next'],
        [],
        ['other entry'],
      ]);
      expect(_spots(t, wordForward, at(0, 5), 4), [
        at(0, 11),
        at(2, 0),
        at(2, 6),
        at(2, 10),
      ]);
      expect(_spots(t, wordBack, at(2, 0), 3), [at(0, 11), at(0, 5), at(0, 0)]);
      expect(_spots(t, wordEnd, at(0, 11), 3), [
        at(0, 14),
        at(2, 4),
        at(2, 10),
      ]);
      expect(wordEnd(t, at(2, 10)), at(2, 10));
    });

    test('an empty line is a word to w and b', () {
      final t = FlatTexts([
        ['a = 1\n\nb = 2'],
      ]);
      expect(_offsets(t, wordForward, at(0, 4), 2), [6, 7]);
      expect(_offsets(t, wordBack, at(0, 7), 2), [6, 4]);
    });

    test('a chip and an emoji are words of their own', () {
      final t = FlatTexts([
        ['see \u{FFFC}, 🇯🇵flag'],
      ]);
      expect(_offsets(t, wordForward, at(0, 0), 4), [4, 5, 7, 11]);
    });

    test('Japanese breaks where its script changes', () {
      final t = FlatTexts([
        ['日本語のテキストです'],
      ]);
      expect(_offsets(t, wordForward, at(0, 0), 3), [3, 4, 8]);
      expect(_offsets(t, wordEnd, at(0, 0), 3), [2, 3, 7]);
    });
  });

  group('W B E, ge and gE', () {
    final t = FlatTexts([
      ['foo.bar(baz) --x next'],
    ]);

    test('W B E take any run of what is not blank as one word', () {
      expect(_offsets(t, bigWordForward, at(0, 0), 3), [13, 17, 20]);
      expect(_offsets(t, bigWordEnd, at(0, 0), 3), [11, 15, 20]);
      expect(_offsets(t, bigWordBack, at(0, 20), 3), [17, 13, 0]);
    });

    test('W takes a chip, an emoji and punctuation into one word', () {
      const family = '👨‍👩‍👧';
      final mixed = FlatTexts([
        ['\u{FFFC}.$family! next'],
      ]);
      const next = 4 + family.length;
      expect(bigWordForward(mixed, at(0, 0)), at(0, next));
      expect(bigWordEnd(mixed, at(0, 0)), at(0, next - 2));
      expect(bigWordBack(mixed, at(0, next)), at(0, 0));
    });

    test('ge ends the word before, punctuation a word of its own; gE '
        'ends the big word before, then stops at the first character', () {
      expect(_offsets(t, wordEndBack, at(0, 17), 4), [15, 14, 11, 10]);
      expect(_offsets(t, bigWordEndBack, at(0, 20), 3), [15, 11, 0]);
    });

    test("ge crosses entries, past those with no text; an entry's start "
        'ends a word; an empty line is a word', () {
      final lines = FlatTexts([
        ['one two'],
        [],
        ['a = 1\n\nb'],
      ]);
      expect(wordEndBack(lines, at(2, 0)), at(0, 6));
      expect(_offsets(lines, wordEndBack, at(2, 7), 2), [6, 4]);
      final joined = FlatTexts([
        ['abc'],
        ['def'],
      ]);
      expect(wordEndBack(joined, at(1, 1)), at(0, 2));
    });
  });

  group('^ and lines', () {
    final t = FlatTexts([
      ['  indented words', '   ', 'x'],
    ]);

    test("^ is the first character but blanks, or a blank line's last", () {
      expect(firstNonBlank(t, at(0, 10)), at(0, 2));
      expect(firstNonBlank(t, at(0, 18)), at(0, 19));
      expect(firstNonBlank(t, at(0, 21)), at(0, 21));
    });

    test('linesDown counts logical lines across entries, stopping at the '
        'last', () {
      final lines = FlatTexts([
        ['one', 'two\nthree'],
        [],
        ['four'],
      ]);
      expect(linesDown(lines, at(0, 5), 0), at(0, 4));
      expect(
        [
          for (final n in [1, 2, 3, 9]) linesDown(lines, at(0, 1), n),
        ],
        [at(0, 4), at(0, 8), at(2, 0), at(2, 0)],
      );
    });
  });

  group('{ }', () {
    final t = FlatTexts([
      ['Para one.', '•', 'item one', 'Para two.'],
      ['Next entry.'],
    ]);

    test('} ends each block, a list item with its marker, then entries', () {
      expect(_spots(t, blockEnd, at(0, 2), 5), [
        at(0, 8),
        at(0, 19),
        at(0, 29),
        at(1, 10),
        at(1, 10),
      ]);
    });

    test('{ starts each block, back across entries', () {
      expect(_spots(t, blockStart, at(1, 4), 5), [
        at(1, 0),
        at(0, 21),
        at(0, 10),
        at(0, 0),
        at(0, 0),
      ]);
    });
  });

  group('gg and G', () {
    test('go to the first and last character with text', () {
      final t = FlatTexts([
        [],
        ['first'],
        ['middle'],
        ['last.'],
        [],
      ]);
      expect(first(t, at(2, 3)), at(1, 0));
      expect(last(t, at(2, 3)), at(3, 4));
    });
  });

  test('a motion reads only its entry and, when it crosses, the next', () {
    final t = FlatTexts([
      for (var i = 0; i < 50; i++) ['Entry $i has words.'],
    ]);
    for (final motion in [
      left,
      right,
      lineStart,
      lineEnd,
      wordBack,
      wordEnd,
      bigWordBack,
      bigWordEnd,
      wordEndBack,
      bigWordEndBack,
      firstNonBlank,
      blockStart,
      blockEnd,
    ]) {
      t.read.clear();
      motion(t, at(25, 6));
      expect(t.read, {25}, reason: '$motion');
    }
    t.read.clear();
    wordForward(t, at(25, 18));
    expect(t.read, {25, 26});
  });
}
