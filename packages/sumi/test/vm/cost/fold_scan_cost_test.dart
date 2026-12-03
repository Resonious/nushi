import 'package:sumi/core.dart';
import 'package:sumi/src/fold/scan.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// About 5 MiB of [block] repeated, `\n` between.
String _fill(String block) {
  final b = StringBuffer();
  while (b.length < 5 << 20) {
    b
      ..write(block)
      ..write('\n');
  }
  return b.toString();
}

void main() {
  setUp(CoreStats.reset);

  // FS4.
  test('the scan reads the text at most twice', skip: 'lane (d)', () {
    final sources = {
      'go': codeLines(300000),
      'json': _fill('{\n  "k": [1, 2, {"n": "v"}],\n  "s": "x"\n},'),
      'python': _fill('class A:\n    def f(self):\n        return """x"""\n'),
      'yaml': _fill('root:\n  - a: 1\n    b: [x, y]\n  map: {k: v}'),
    };
    for (final MapEntry(key: id, value: raw) in sources.entries) {
      final doc = CodeDocument.fromRaw(raw);
      CoreStats.reset();
      FoldScan(doc, LanguageProfile.forLanguage(id), tabSize: 4).run();
      expect(
        CoreStats.foldScanUnits,
        lessThanOrEqualTo(2 * (doc.length + 32 * doc.lineCount)),
        reason: id,
      );
    }
  });
}
