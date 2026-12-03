import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

void main() {
  setUp(() {
    CoreStats.reset();
    debugDefaultExecutor = SyncExecutor();
  });

  // EX4.
  test('one small message a key', skip: 'lane (i)', () {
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
}
