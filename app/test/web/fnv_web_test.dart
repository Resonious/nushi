// FNV-1a on the phone, in a real browser: the hashes pick a project
// tile's and a person's color and name review comments and findings, so
// the phone must get the Mac's values (`test/fnv_test.dart` pins those).
// Run with: flutter test --platform chrome test/web
@TestOn('browser')
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/text/fnv.dart';

void main() {
  test("FNV-1a gives the Mac's values in a browser", () {
    expect(fnv1a32Units(''.codeUnits), 0x811c9dc5);
    expect(fnv1a32Units('a'.codeUnits), 0xe40c292c);
    expect(fnv1a32Units(utf8.encode('foobar')), 0xbf9cf968);
    expect(fnv1a32Units('/home/sam/code/tiles'.codeUnits), 0x59543215);
    expect(fnv1a32Units('日本語のテキスト'.codeUnits), 0xa12d849c);
    expect(
      fnv1a32Units(utf8.encode('notes.md\n12\nThe count is off by one')),
      0xf7675e9e,
    );
  });
}
