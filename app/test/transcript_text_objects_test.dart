import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/transcript_text_objects.dart';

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
}
