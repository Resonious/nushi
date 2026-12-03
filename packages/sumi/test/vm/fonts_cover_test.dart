import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/testing.dart';

import 'support/fonts.dart';

/// Whether [unit] is drawn with the CJK font: kana, kanji, CJK
/// punctuation and the full-width forms.
bool _cjk(int unit) =>
    (unit >= 0x3000 && unit <= 0x30FF) ||
    (unit >= 0x3400 && unit <= 0x9FFF) ||
    (unit >= 0xFF00 && unit <= 0xFFEF);

/// The glyph id [font] (an OpenType file) maps [rune] to through its
/// Unicode BMP cmap (format 4); 0 when it has none (.notdef).
int _glyphOf(ByteData font, int rune) {
  final tables = font.getUint16(4);
  for (var i = 0; i < tables; i++) {
    final record = 12 + 16 * i;
    final tag = String.fromCharCodes([
      for (var k = 0; k < 4; k++) font.getUint8(record + k),
    ]);
    if (tag != 'cmap') continue;
    final cmap = font.getUint32(record + 8);
    final subtables = font.getUint16(cmap + 2);
    for (var j = 0; j < subtables; j++) {
      final entry = cmap + 4 + 8 * j;
      final platform = font.getUint16(entry);
      final encoding = font.getUint16(entry + 2);
      final at = cmap + font.getUint32(entry + 4);
      if (platform != 3 || encoding != 1 || font.getUint16(at) != 4) continue;
      final segments = font.getUint16(at + 6) ~/ 2;
      final ends = at + 14;
      final starts = ends + 2 * segments + 2;
      final deltas = starts + 2 * segments;
      final offsets = deltas + 2 * segments;
      for (var g = 0; g < segments; g++) {
        if (font.getUint16(ends + 2 * g) < rune) continue;
        final first = font.getUint16(starts + 2 * g);
        if (first > rune) return 0;
        final delta = font.getUint16(deltas + 2 * g);
        final offset = font.getUint16(offsets + 2 * g);
        if (offset == 0) return (rune + delta) & 0xFFFF;
        final glyph = font.getUint16(
          offsets + 2 * g + offset + 2 * (rune - first),
        );
        return glyph == 0 ? 0 : (glyph + delta) & 0xFFFF;
      }
      return 0;
    }
  }
  throw StateError('no Unicode BMP cmap');
}

void main() {
  group('C.4.2', () {
    // Every CJK unit a fixture, the pool or a test literal draws (the
    // app's code view tests included) is in chars.txt, and every
    // chars.txt code point is in the subset.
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
        // The app's code view tests draw their literals with this subset
        // too (goldens 1, 2 and 4, the renders).
        for (final f in Directory('../../app/test').listSync())
          if (f is File &&
              f.uri.pathSegments.last.startsWith('sumi_') &&
              f.path.endsWith('.dart'))
            ...f.readAsStringSync().runes,
      }.where(_cjk).toSet();
      expect(drawn.difference(chars), isEmpty);
      final fonts = (await t.runAsync(loadTestFonts))!;
      expect(fonts.cjk, cjkFamily);
      expect(File(cjkFile).lengthSync(), lessThan(200 * 1024));
      // Every chars.txt code point has a glyph in the subset's cmap.
      final font = ByteData.sublistView(File(cjkFile).readAsBytesSync());
      final lacking = [
        for (final rune in chars)
          if (rune != 0x0A && _glyphOf(font, rune) == 0)
            String.fromCharCode(rune),
      ];
      expect(_glyphOf(font, 0xE000), 0, reason: 'a code point it lacks');
      expect(lacking, isEmpty);
    });
  });
}
