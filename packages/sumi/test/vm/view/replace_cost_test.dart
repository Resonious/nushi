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
      final lines = codeLines(300000).split('\n');
      final raw = lines.join('\n');
      expect(raw.length, greaterThanOrEqualTo(5 << 20));
      final c = testController(raw);
      await pumpCode(t, c);
      c.restore(const CodePlace(topLine: 150000, line: 150000));
      await t.pump();
      lines[150005] = '${lines[150005]} // changed';
      final next = lines.join('\n');
      CodeTextStats.reset();
      CodeText.debugDeterministicCaret = true;
      c.replaceAll(next);
      await t.pump();
      expect(CoreStats.linesCompared, lessThanOrEqualTo(2 * lines.length));
      // Units read by those compares: at most the old and new lengths.
      expect(CoreStats.unitsScanned, greaterThan(0));
      expect(
        CoreStats.unitsScanned,
        lessThanOrEqualTo(raw.length + next.length),
      );
      expect(CodeTextStats.paragraphsBuilt, lessThanOrEqualTo(1));
      expect(c.place.topLine, 150000);
    });
  });
}
