import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/transcript_flat.dart';

void main() {
  group('flat text', () {
    final f = FlatText(['One two', 'code\n\nmore', 'end']);

    test('parts are joined by a line break and found again', () {
      expect(f.text, 'One two\ncode\n\nmore\nend');
      expect(f.starts, [0, 8, 19]);
      expect(f.partOf(0), 0);
      expect(f.partOf(7), 0, reason: 'the separator is its line’s end');
      expect(f.partOf(8), 1);
      expect(f.partOf(19), 2);
      expect(f.partEnd(0), 7);
      expect(f.partEnd(2), f.length);
    });

    test('lines run between breaks; an empty one is a stop', () {
      expect(f.lineStart(10), 8);
      expect(f.lineEnd(10), 12);
      expect(f.emptyLine(13), isTrue);
      expect(f.stop(13), 13, reason: 'the empty line');
      expect(f.stop(12), 11, reason: 'a break goes back to its last char');
      expect(f.stop(99), f.length - 1);
      expect(FlatText([]).stop(0), -1);
    });

    test('a list’s marker is one block with its item', () {
      final list = FlatText(['Intro.', '•', 'item one', '1.', 'item two']);
      expect(list.blocks, [(0, 6), (7, 17), (18, 29)]);
      expect(list.blockOf(8), 1);
      expect(list.blockOf(28), 2);
    });
  });

  group('word classes', () {
    test('as Vim tells words apart', () {
      expect(wordClass('a'), WordClass.word);
      expect(wordClass('_'), WordClass.word);
      expect(wordClass('7'), WordClass.word);
      expect(wordClass('é'), WordClass.word);
      expect(wordClass('.'), WordClass.punctuation);
      expect(wordClass('{'), WordClass.punctuation);
      expect(wordClass(' '), WordClass.blank);
      expect(wordClass('\n'), WordClass.blank);
      expect(wordClass(''), WordClass.blank);
      expect(wordClass('\u{FFFC}'), WordClass.chip);
      expect(wordClass('👨‍👩‍👧'), WordClass.emoji);
      expect(wordClass('🇯🇵'), WordClass.emoji);
      expect(wordClass('漢'), WordClass.han);
      expect(wordClass('ひ'), WordClass.hiragana);
      expect(wordClass('カ'), WordClass.katakana);
      expect(wordClass('ー'), WordClass.katakana);
    });
  });

  test('a flat text’s placeholder is Flutter’s', () {
    expect(String.fromCharCode(placeholderChar), '\u{FFFC}');
  });
}
