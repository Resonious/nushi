import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/transcript_flat.dart';
import 'package:nushi/transcript_motions.dart';

/// Entries of parts, as motions read them; counts the entries read.
class _Texts implements Texts {
  new(List<List<String>> entries)
    : _flat = [for (final e in entries) FlatText(e)];

  final List<FlatText> _flat;
  final read = <int>{};

  @override
  int get length => _flat.length;

  @override
  FlatText flat(int i) {
    read.add(i);
    return _flat[i];
  }
}

Spot _at(int entry, int offset) => (entry: entry, offset: offset);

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
      final t = _Texts([
        [text],
      ]);
      const family = '👨‍👩‍👧'.length;
      const flag = '🇯🇵'.length;
      final forward = _offsets(t, right, _at(0, 0), 5);
      expect(forward, [
        1,
        1 + family,
        2 + family,
        2 + family + flag,
        2 + family + flag,
      ]);
      expect(_offsets(t, left, _at(0, forward.last), 5), [
        2 + family,
        1 + family,
        1,
        0,
        0,
      ]);
    });

    test('stay on their logical line', () {
      final t = _Texts([
        ['ab', 'cd'],
      ]);
      expect(right(t, _at(0, 1)), _at(0, 1));
      expect(left(t, _at(0, 3)), _at(0, 3));
      expect(right(t, _at(0, 3)), _at(0, 4));
    });
  });

  group(r'0 and $', () {
    test('go to the logical line’s ends, past trailing blanks', () {
      final t = _Texts([
        ['First line', '  indented words   ', 'last'],
      ]);
      const mid = 11 + 5; // inside "indented"
      expect(lineStart(t, _at(0, mid)), _at(0, 11));
      expect(lineEnd(t, _at(0, mid)), _at(0, 11 + 15));
      expect(lineEnd(t, _at(0, 0)), _at(0, 9));
    });

    test('are text order on a right-to-left line', () {
      const arabic = 'مرحبا بالعالم';
      final t = _Texts([
        ['Before', arabic],
      ]);
      expect(lineStart(t, _at(0, 10)), _at(0, 7));
      expect(lineEnd(t, _at(0, 10)), _at(0, 7 + arabic.length - 1));
    });

    test('a code block’s lines are lines of their own', () {
      final t = _Texts([
        ['retries = 3\ntimeout = 9'],
      ]);
      expect(lineStart(t, _at(0, 15)), _at(0, 12));
      expect(lineEnd(t, _at(0, 2)), _at(0, 10));
    });
  });

  group('w b e', () {
    final sentence = _Texts([
      ['The cache is warm. Tests pass.'],
    ]);

    test('e five times from the first word ends each word, then the stop', () {
      expect(_offsets(sentence, wordEnd, _at(0, 0), 5), [2, 8, 11, 16, 17]);
    });

    test('w starts each word, a run of punctuation one of its own', () {
      expect(_offsets(sentence, wordForward, _at(0, 0), 7), [
        4,
        10,
        13,
        17,
        19,
        25,
        29,
      ]);
      final t = _Texts([
        ['foo.bar(baz) --x'],
      ]);
      expect(_offsets(t, wordForward, _at(0, 0), 6), [3, 4, 7, 8, 11, 13]);
    });

    test('b goes back word by word', () {
      expect(_offsets(sentence, wordBack, _at(0, 29), 7), [
        25,
        19,
        17,
        13,
        10,
        4,
        0,
      ]);
      expect(wordBack(sentence, _at(0, 0)), _at(0, 0));
    });

    test('cross lines and entries, past entries with no text', () {
      final t = _Texts([
        ['last words', 'next'],
        [],
        ['other entry'],
      ]);
      expect(_spots(t, wordForward, _at(0, 5), 4), [
        _at(0, 11),
        _at(2, 0),
        _at(2, 6),
        _at(2, 10),
      ]);
      expect(_spots(t, wordBack, _at(2, 0), 3), [
        _at(0, 11),
        _at(0, 5),
        _at(0, 0),
      ]);
      expect(_spots(t, wordEnd, _at(0, 11), 3), [
        _at(0, 14),
        _at(2, 4),
        _at(2, 10),
      ]);
      expect(wordEnd(t, _at(2, 10)), _at(2, 10));
    });

    test('an empty line is a word to w and b', () {
      final t = _Texts([
        ['a = 1\n\nb = 2'],
      ]);
      expect(_offsets(t, wordForward, _at(0, 4), 2), [6, 7]);
      expect(_offsets(t, wordBack, _at(0, 7), 2), [6, 4]);
    });

    test('a chip and an emoji are words of their own', () {
      final t = _Texts([
        ['see \u{FFFC}, 🇯🇵flag'],
      ]);
      expect(_offsets(t, wordForward, _at(0, 0), 4), [4, 5, 7, 11]);
    });

    test('Japanese breaks where its script changes', () {
      final t = _Texts([
        ['日本語のテキストです'],
      ]);
      expect(_offsets(t, wordForward, _at(0, 0), 3), [3, 4, 8]);
      expect(_offsets(t, wordEnd, _at(0, 0), 3), [2, 3, 7]);
    });
  });

  group('{ }', () {
    final t = _Texts([
      ['Para one.', '•', 'item one', 'Para two.'],
      ['Next entry.'],
    ]);

    test('} ends each block, a list item with its marker, then entries', () {
      expect(_spots(t, blockEnd, _at(0, 2), 5), [
        _at(0, 8),
        _at(0, 19),
        _at(0, 29),
        _at(1, 10),
        _at(1, 10),
      ]);
    });

    test('{ starts each block, back across entries', () {
      expect(_spots(t, blockStart, _at(1, 4), 5), [
        _at(1, 0),
        _at(0, 21),
        _at(0, 10),
        _at(0, 0),
        _at(0, 0),
      ]);
    });
  });

  group('gg and G', () {
    test('go to the first and last character with text', () {
      final t = _Texts([
        [],
        ['first'],
        ['middle'],
        ['last.'],
        [],
      ]);
      expect(first(t, _at(2, 3)), _at(1, 0));
      expect(last(t, _at(2, 3)), _at(3, 4));
    });
  });

  group('text objects', () {
    final t = _Texts([
      ['The cache  is warm.', 'Next block.'],
    ]);

    test('iw is the word, or the blanks', () {
      expect(innerWord(t, _at(0, 6)), (from: _at(0, 4), to: _at(0, 8)));
      expect(innerWord(t, _at(0, 9)), (from: _at(0, 9), to: _at(0, 10)));
      expect(innerWord(t, _at(0, 18)), (from: _at(0, 18), to: _at(0, 18)));
    });

    test('aw takes the blanks after, else those before', () {
      expect(aWord(t, _at(0, 6)), (from: _at(0, 4), to: _at(0, 10)));
      expect(aWord(t, _at(0, 15)), (from: _at(0, 13), to: _at(0, 17)));
      expect(aWord(t, _at(0, 9)), (from: _at(0, 9), to: _at(0, 12)));
    });

    test('ip and ap are the block', () {
      expect(block(t, _at(0, 3)), (from: _at(0, 0), to: _at(0, 18)));
      expect(block(t, _at(0, 22)), (from: _at(0, 20), to: _at(0, 30)));
    });
  });

  test('a motion reads only its entry and, when it crosses, the next', () {
    final t = _Texts([
      for (var i = 0; i < 50; i++) ['Entry $i has words.'],
    ]);
    for (final motion in [
      left,
      right,
      lineStart,
      lineEnd,
      wordBack,
      wordEnd,
      blockStart,
      blockEnd,
    ]) {
      t.read.clear();
      motion(t, _at(25, 6));
      expect(t.read, {25}, reason: '$motion');
    }
    t.read.clear();
    wordForward(t, _at(25, 18));
    expect(t.read, {25, 26});
  });
}
