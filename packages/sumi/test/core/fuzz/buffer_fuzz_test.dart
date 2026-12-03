import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

import '../model/driver.dart';

/// Seeds 1 to 200 on the VM, 1 to 20 under dart2js (A.15).
const _seeds = identical(0, 0.0) ? 20 : 200;

void main() {
  setUp(() {
    CoreStats.reset();
    debugDefaultExecutor = SyncExecutor();
  });

  test('document, history and folds hold their invariants', () {
    for (var seed = 1; seed <= _seeds; seed++) {
      final failure = Driver.fuzz(seed);
      if (failure != null) fail(failure);
    }
  });
}
