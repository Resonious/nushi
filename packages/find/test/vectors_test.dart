import 'dart:convert';
import 'dart:io';

import 'package:find/find.dart';
import 'package:test/test.dart';

/// The cases the daemon's find shares with this one (its Go test reads
/// them too), from the repository's root.
const _vectors = '../../internal/textfind/testdata/fold_vectors.json';

/// [text]'s UTF-16 offset [at] in runes (code points).
int _runes(String text, int at) => text.substring(0, at).runes.length;

void main() {
  final file =
      jsonDecode(File(_vectors).readAsStringSync()) as Map<String, dynamic>;
  final cases = (file['cases'] as List).cast<Map<String, dynamic>>();

  test('there are cases, and each the daemon alone matches says why', () {
    expect(cases, isNotEmpty);
    for (final c in cases) {
      if (c.containsKey('goOnly')) {
        expect(c['goOnly'], isA<String>().having((s) => s, 'note', isNotEmpty));
      }
    }
  });

  for (final c in cases) {
    final name = c['name'] as String;
    test(name, () {
      final text = c['text'] as String;
      final hits = [
        for (final (s, e) in Query(c['query'] as String).hitsIn(text))
          [_runes(text, s), _runes(text, e)],
      ];
      expect(hits, c['hits']);
    }, skip: c['goOnly'] as String?);
  }
}
