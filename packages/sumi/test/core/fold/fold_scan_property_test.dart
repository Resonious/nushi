import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/src/fold/scan.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const List<String?> _ids = [
  'go', 'dart', 'javascript', 'rust', 'java', 'css', 'json', 'python', //
  'yaml', 'ruby', 'bash', 'sql', 'xml', 'markdown', null,
];

const _bits = [
  '{', '}', '(', ')', '[', ']', '"', "'", '`', '/*', '*/', '//', '#', //
  '"""', "'''", '  ', '\t', 'x', 'if y:', '- a', '# h', '```', '--', 'end',
];

void main() {
  setUp(CoreStats.reset);

  // FS3.
  test('ranges never cross', skip: 'lane (d)', () {
    for (var seed = 1; seed <= 200; seed++) {
      final r = Random(seed);
      final lines = [
        for (var l = 0; l < 60; l++)
          [
            for (var k = r.nextInt(6); k > 0; k--)
              _bits[r.nextInt(_bits.length)],
          ].join(),
      ];
      final doc = CodeDocument.fromLines(lines);
      for (final id in _ids) {
        final scan = FoldScan(
          doc,
          LanguageProfile.forLanguage(id),
          tabSize: 4,
        ).run();
        final stack = <int>[];
        for (var i = 0; i < scan.headers.length; i++) {
          final h = scan.headers[i];
          final last = scan.lastHidden[i];
          final why = 'seed $seed, $id, range $i';
          expect(last, greaterThanOrEqualTo(h + 1), reason: why);
          if (i > 0) expect(h, greaterThan(scan.headers[i - 1]), reason: why);
          while (stack.isNotEmpty && stack.last < h) {
            stack.removeLast();
          }
          if (stack.isNotEmpty) {
            expect(last, lessThanOrEqualTo(stack.last), reason: why);
          }
          stack.add(last);
        }
        expect(scan.indentColumns.length, doc.lineCount);
      }
    }
  });
}
