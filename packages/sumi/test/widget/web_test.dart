@TestOn('browser')
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/render/code_text_element.dart';
import 'package:sumi/src/work/sliced_executor.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/fakes.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

void main() {
  group('B.13', () {
    // The web is read-only: no TextInputConnection opens, not even for a
    // printable key, the scope inside the view says read-only, and
    // background work runs on the controller's own SlicedExecutor, whose
    // idle-task slices settle the spans in a few frames.
    testWidgets('read only on web', (t) async {
      final saved = debugDefaultExecutor;
      debugDefaultExecutor = null;
      addTearDown(() => debugDefaultExecutor = saved);
      // Idle tasks run between frames here, as in a browser; the default
      // strategy starves them under the test's fake clock (see
      // CodeTextController._idle).
      final strategy = t.binding.schedulingStrategy;
      t.binding.schedulingStrategy = ({
        required priority,
        required scheduler,
      }) => true;
      addTearDown(() => t.binding.schedulingStrategy = strategy);

      final c = testController('alpha\nbeta', language: 'go', syntax: oneSpan);
      expect(modelOf(c).debugExecutor, isA<SlicedExecutor>());
      await pumpFocused(t, c);
      var frames = 0;
      while (!c.debugSpansSettled && frames < 10) {
        await t.pump(const Duration(milliseconds: 16));
        frames++;
      }
      expect(c.debugSpansSettled, isTrue, reason: 'after $frames frames');
      expect(highlightsOf(c).spansAt(0, 0), isNotNull);

      expect(CodeText.readOnlyAt(t.element(find.byType(CodeTextBox))), isTrue);
      expect(CodeText.readOnlyAt(t.element(find.byType(CodeText))), isNull);
      await press(t, LogicalKeyboardKey.keyA);
      expect(t.testTextInput.hasAnyClients, isFalse);
      expect(
        t.testTextInput.log.map((call) => call.method),
        isNot(contains('TextInput.setClient')),
      );
    });
  });
}
