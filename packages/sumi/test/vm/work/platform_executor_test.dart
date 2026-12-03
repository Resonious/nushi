import 'package:sumi/core.dart';
import 'package:sumi/src/work/isolate_executor.dart';
import 'package:test/test.dart';

void main() {
  // EX3, the VM half.
  test('the VM gets the isolate', () {
    debugDefaultExecutor = null;
    expect(platformExecutor(), same(IsolateExecutor.shared));
    final sync = SyncExecutor();
    debugDefaultExecutor = sync;
    addTearDown(() => debugDefaultExecutor = null);
    expect(platformExecutor(), same(sync));
  });
}
