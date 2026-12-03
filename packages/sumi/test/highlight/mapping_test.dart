import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/testing.dart';

import '../support/widget/deltas.dart';
import '../support/widget/editing.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';
import 'engines.dart';

// Spans while typing (B.7.2): kept and mapped through each keystroke
// until the worker answers, and held out of the worker while an input
// method composes (B-D14).

void main() {
  setUp(engineCalls.clear);

  group('B-HL-7', () {
    // Typing keeps the neighbouring lines' colours and the edited line's
    // mapped spans until the answer, which is held in flight with runOne:
    // no line goes plain in between.
    testWidgets('no flash', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final lines = [for (var i = 0; i < 40; i++) 'value_$i = $i'];
      final c = await pumpEditable(
        t,
        lines.join('\n'),
        language: 'go',
        syntax: recording,
      );
      await settleWork(t);
      final spans = highlightsOf(c);
      expect(spans.spansAt(5, 0), isNotNull);
      caretAt(c, c.document.lineEnd(5));
      await t.pump();
      await typeText(t, 'x');
      for (final line in [4, 5, 6]) {
        expect(spans.spansAt(line, 0), isNotNull, reason: 'line $line');
      }
      // The edited line's span reaches the typed character.
      final edited = spans.spansAt(5, 0)!;
      expect(edited[1], c.document.lineLength(5));
      await t.pump(const Duration(milliseconds: 250));
      expect(testExecutor.runOne(), isTrue);
      for (final line in [4, 5, 6]) {
        expect(spans.spansAt(line, 0), isNotNull, reason: 'line $line');
      }
      await settleWork(t);
      expect(c.debugSpansSettled, isTrue);
      expect(spans.spansAt(5, 0)?.toList(), [0, lines[5].length + 1, 1]);
    });
  });

  group('B-HL-8', () {
    // Nothing goes to the worker while a composition is open; its commit
    // is one change.
    testWidgets('composing held', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(
        t,
        'first line\nsecond line',
        caret: 5,
        language: 'go',
        syntax: recording,
      );
      await settleWork(t);
      final messages = CoreStats.workerMessages;
      final units = CoreStats.workerUnitsSent;
      await compose(t, 'に');
      await compose(t, 'にほ');
      await compose(t, 'にほん');
      await t.pump(const Duration(seconds: 1));
      testExecutor.flush();
      expect(CoreStats.workerMessages, messages);
      expect(CoreStats.workerUnitsSent, units);
      await commit(t, '日本');
      expect(c.document.text, 'first日本 line\nsecond line');
      expect(CoreStats.workerMessages, messages + 1);
    });
  });
}
