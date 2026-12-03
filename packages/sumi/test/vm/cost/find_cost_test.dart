import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

void main() {
  setUp(CoreStats.reset);

  // FN1.
  test('reading in order walks each leaf once', skip: 'lane (a)', () {
    final doc = CodeDocument.fromRaw(codeLines(300000));
    final reader = doc.lineReader();
    CoreStats.reset();
    for (var l = 0; l < reader.lineCount; l++) {
      reader.textOf(l);
    }
    expect(CoreStats.leafVisits, lessThanOrEqualTo(doc.leafCount + doc.depth));
  });
}
