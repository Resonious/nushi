import 'dart:io';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

import '../core/model/driver.dart';

/// `NUSHI_EDITOR_FUZZ=<n>` runs n more seeds locally; it never gates (A.15).
final int _seeds =
    int.tryParse(Platform.environment['NUSHI_EDITOR_FUZZ'] ?? '') ?? 0;

void main() {
  setUp(() {
    CoreStats.reset();
    debugDefaultExecutor = SyncExecutor();
  });

  test('deep fuzz', skip: 'lane (i)', () {
    for (var seed = 201; seed < 201 + _seeds; seed++) {
      final d = Driver(mixedEndings(10, seed: seed));
      final list = ops(seed, 200);
      final wrong = d.run(list);
      d.model.dispose();
      if (wrong != null) {
        bool fails(List<Op> l) {
          final again = Driver(mixedEndings(10, seed: seed));
          final out = again.run(l) != null;
          again.model.dispose();
          return out;
        }

        fail('seed $seed: ${wrong.$2}; ${opsLiteral(shrink(list, fails))}');
      }
    }
  });
}
