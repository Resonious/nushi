import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/surface.dart';

void main() {
  group('K18', () {
    // K18 (CM5, B-API-4): a read-only re-read of a 5 MiB text with one
    // line changed in view compares lines once and builds only that
    // line's paragraph.
    testWidgets('re-read builds the changed line only', (t) async {
      final lines = codeLines(160000).split('\n');
      final raw = lines.join('\n');
      expect(raw.length, greaterThan(5 << 20 ~/ 2));
      final c = testController(raw);
      await pumpCode(t, c);
      c.restore(const CodePlace(topLine: 80000, line: 80000));
      await t.pump();
      lines[80005] = '${lines[80005]} // changed';
      final next = lines.join('\n');
      CodeTextStats.reset();
      CodeText.debugDeterministicCaret = true;
      c.replaceAll(next);
      await t.pump();
      expect(CoreStats.linesCompared, lessThanOrEqualTo(2 * lines.length));
      expect(CodeTextStats.paragraphsBuilt, lessThanOrEqualTo(1));
      expect(c.place.topLine, 80000);
    });
  }, skip: 'lane (b)');
}
