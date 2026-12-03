import 'dart:io';

import 'package:test/test.dart';

void main() {
  // B-API-7: lib imports nothing of the app, find, diff_view or a
  // highlighter; its packages are its own, meta, characters and Flutter.
  test('self-contained', () {
    const allowed = ['sumi', 'meta', 'characters', 'flutter'];
    final uri = RegExp(
      '^(?:import|export)\\s+[\'"]package:([a-z_0-9]+)/',
      multiLine: true,
    );
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      for (final m in uri.allMatches(e.readAsStringSync())) {
        expect(allowed, contains(m.group(1)), reason: e.path);
      }
    }
  });
}
