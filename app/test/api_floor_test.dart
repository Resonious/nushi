// Gates expire by rule, not by memory (ADR 0004): a `const <name>Api`
// at or below apiFloor guards a daemon the app no longer works with, so
// it goes, with its old-daemon branch and test, when the floor passes it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';

void main() {
  test('no API gate is at or below the floor', () {
    final gate = RegExp(r'const (\w+Api) = (\d+);');
    final expired = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.startsWith('lib/gen/')) continue;
      for (final m in gate.allMatches(f.readAsStringSync())) {
        final (name, api) = (m[1]!, int.parse(m[2]!));
        if (api <= apiFloor) {
          expired.add('$name = $api (${f.path})');
        }
      }
    }
    expect(
      expired,
      isEmpty,
      reason:
          'at or below apiFloor ($apiFloor): delete each gate with its '
          'old-daemon branch and test',
    );
  });
}
