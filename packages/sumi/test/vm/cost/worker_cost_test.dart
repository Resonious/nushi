import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

void main() {
  setUp(() {
    CoreStats.reset();
    debugDefaultExecutor = SyncExecutor();
  });

  // EX4.
  test('one small message a key', () {
    final m = CodeModel(codeLines(300000));
    addTearDown(m.dispose);
    expect(CoreStats.workerFullTexts, 1);
    for (final text in ['k', 'longer typed text', '日本']) {
      CoreStats.reset();
      m.run((s) => insertText(s, text));
      expect(CoreStats.workerMessages, 1);
      expect(CoreStats.workerUnitsSent, lessThanOrEqualTo(text.length + 64));
    }
    expect(CoreStats.workerFullTexts, 0);
  });

  // EX4's worker side, A.3.2: the worker's per-line tables splice by
  // blocks, as the UI's do (on the web it runs on the UI thread).
  test("the worker's side tables splice locally", () {
    final executor = SyncExecutor();
    final m = CodeModel(codeLines(300000), executor: executor);
    addTearDown(m.dispose);
    executor.flush();
    const keys = 200;
    final blocks = (m.doc.lineCount + keys) ~/ 32 + 1;
    final b = (log(blocks + 1) / ln2).ceil();
    var writes = 0;
    for (var i = 0; i < keys; i++) {
      m.run((s) => insertText(s, '\n'));
      CoreStats.reset();
      executor.flush();
      writes += CoreStats.sideTableWrites;
    }
    expect(writes, greaterThan(0));
    expect(
      writes,
      lessThanOrEqualTo(
        keys * (3 * 128 + 2 * b) + (keys / 32).ceil() * 2 * blocks,
      ),
    );
  });
}
