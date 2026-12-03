import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _pieces = [
  'abc', 'x = 1;', '日本語', 'かな', '👩‍💻', '🇯🇵', '\n', '\r\n', '\r', '\t', //
  '\u0000', '﻿', 'é', ' ',
];

/// A string of [n] pieces by Random([seed]).
String _sample(int seed, int n) {
  final r = Random(seed);
  return [for (var i = 0; i < n; i++) _pieces[r.nextInt(_pieces.length)]]
      .join();
}

void main() {
  setUp(CoreStats.reset);

  // TX1.
  test('raw text comes back byte for byte', skip: 'lane (a)', () {
    for (var seed = 1; seed <= 200; seed++) {
      for (var i = 0; i < 500; i++) {
        final s = _sample(seed * 1000 + i, i % 40);
        for (final raw in [s, '$s\n', '$s\r\n']) {
          expect(
            CodeDocument.fromRaw(raw).toRawString(),
            raw,
            reason: 'seed $seed, string $i',
          );
        }
      }
    }
  });
}
