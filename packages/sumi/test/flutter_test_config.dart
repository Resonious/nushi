import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

/// Every test of the package, VM and Chrome alike (C.4.1, C.4.4): a tap
/// that lands on nothing fails its test; each test starts with every
/// counter at 0, the caret held still and a fresh `SyncExecutor` as the
/// default, so no test sees what another left and nothing runs on an
/// isolate unless a test under `test/vm` starts one. No goldens here: the
/// app's `sumi_golden_test` draws them on macOS.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  WidgetController.hitTestWarningShouldBeFatal = true;
  setUp(() {
    CodeTextStats.reset();
    CodeText.debugDeterministicCaret = true;
    debugDefaultExecutor = SyncExecutor();
  });
  await testMain();
}
