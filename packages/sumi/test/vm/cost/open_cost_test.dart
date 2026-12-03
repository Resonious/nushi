import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

void main() {
  setUp(CoreStats.reset);

  // TX9, K1's build.
  test('open scans the text once', skip: 'lane (a)', () {
    final raw = codeLines(300000);
    CoreStats.reset();
    final doc = CodeDocument.fromRaw(raw);
    expect(doc.lineCount, 300000);
    expect(
      CoreStats.unitsScanned,
      lessThanOrEqualTo(raw.length + doc.lineCount),
    );
    expect(CoreStats.unitsJoined, 0);
  });
}
