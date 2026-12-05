import 'dart:convert';

import 'package:sumi/core.dart';
import 'package:test/test.dart';

void main() {
  // FD5: fnv1a32's values over code units, which kept folds store and the
  // app keeps through fnv1a32Units, the same under dart2js.
  test('hash is the same on every compiler', () {
    expect(fnv1a32(''), 0x811c9dc5);
    expect(fnv1a32('a'), 0xe40c292c);
    expect(fnv1a32('func main() {'), 0x50679bfe);
    expect(fnv1a32('日本語のテキスト'), 0xa12d849c);
    expect(fnv1a32('👩‍💻 emoji'), 0x27df4728);
  });

  test('any units hash the same on every compiler', () {
    expect(fnv1a32Units(''.codeUnits), 0x811c9dc5);
    expect(fnv1a32Units('a'.codeUnits), 0xe40c292c);
    expect(fnv1a32Units(utf8.encode('foobar')), 0xbf9cf968);
    const text = '日本語のテキスト 👩‍💻';
    expect(fnv1a32Units(text.codeUnits), fnv1a32(text));
  });
}
