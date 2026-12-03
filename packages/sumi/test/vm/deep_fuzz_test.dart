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

  test('deep fuzz', () {
    for (var seed = 201; seed < 201 + _seeds; seed++) {
      final failure = Driver.fuzz(seed);
      if (failure != null) fail(failure);
    }
  });
}
