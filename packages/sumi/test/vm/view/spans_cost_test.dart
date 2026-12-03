import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/highlight/highlight_job.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../highlight/engines.dart';
import '../../support/widget/surface.dart';

void main() {
  setUp(engineCalls.clear);

  group('K15', () {
    // K15 (S2 part), B-HL-4 to B-HL-6: opening a 1 MiB file with a
    // language builds its engine once, asks for the spans of the lines in
    // view only on the first frame, hands no window call more than the
    // window's units and runs one whole pass.
    testWidgets('open with a language', (t) async {
      final raw = codeLines(61000);
      expect(raw.length, greaterThanOrEqualTo(1 << 20));
      final c = testController(raw, language: 'go', syntax: recording);
      await pumpCode(t, c);
      expect(CodeTextStats.spanLinesRequested, greaterThan(0));
      expect(
        CodeTextStats.spanLinesRequested,
        lessThanOrEqualTo(surfaceBudget),
      );
      await settleWork(t);
      expect(CoreStats.engineBuilds, 1);
      expect(CoreStats.wholePassesStarted, 1);
      expect(engineCalls, isNotEmpty);
      for (final (lines, units) in engineCalls) {
        if (lines == c.document.lineCount) continue;
        expect(units, lessThanOrEqualTo(HighlightJob.windowUnits));
      }
      expect(c.debugSpansSettled, isTrue);
    });
  });
}
