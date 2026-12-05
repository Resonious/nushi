import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/text/fnv.dart';

void main() {
  test("FNV-1a's values are the published ones: they are kept, so frozen", () {
    expect(fnv1a32Units(''.codeUnits), 0x811c9dc5);
    expect(fnv1a32Units('a'.codeUnits), 0xe40c292c);
    expect(fnv1a32Units(utf8.encode('foobar')), 0xbf9cf968);
  });
}
