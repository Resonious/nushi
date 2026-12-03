import 'package:sumi/core.dart';
import 'package:test/test.dart';

void main() {
  // OM6.
  test('cells per cluster', skip: 'lane (h)', () {
    const vectors = {
      'a': 1, '日': 2, 'ｱ': 1, '　': 2, 'α': 1, '👨‍👩‍👧': 2, //
      '❤️': 2, 'é': 1, '​': 0,
    };
    for (final MapEntry(key: text, value: cells) in vectors.entries) {
      expect(cellsOf(text), cells, reason: text);
    }
    expect(cellsOf('日本語abc'), 9);
  });
}
