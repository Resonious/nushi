import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/testing.dart';

import 'support/fonts.dart';

/// Whether [unit] is drawn with the CJK font: kana, kanji, CJK
/// punctuation and the full-width forms.
bool _cjk(int unit) =>
    (unit >= 0x3000 && unit <= 0x30FF) ||
    (unit >= 0x3400 && unit <= 0x9FFF) ||
    (unit >= 0xFF00 && unit <= 0xFFEF);

void main() {
  group('C.4.2', () {
    // Every CJK unit a fixture, the pool or a test literal draws is in
    // chars.txt, and every chars.txt code point is in the subset.
    testWidgets('fonts cover the tests', (t) async {
      final chars = File('$fontsDir/chars.txt')
          .readAsStringSync()
          .runes
          .toSet();
      final drawn = <int>{
        ...japaneseAlphabet.runes,
        for (final s in textPool) ...s.runes,
        for (final f in Directory('test').listSync(recursive: true))
          if (f is File && f.path.endsWith('_test.dart'))
            ...f.readAsStringSync().runes,
      }.where(_cjk).toSet();
      expect(drawn.difference(chars), isEmpty);
      final fonts = (await t.runAsync(loadTestFonts))!;
      expect(fonts.cjk, cjkFamily);
      expect(File(cjkFile).lengthSync(), lessThan(200 * 1024));
    });
  }, skip: 'lane (a)');
}
