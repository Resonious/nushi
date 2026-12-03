import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-TABLE-4', () {
    // An override to null unbinds; an override to another activator binds
    // it.
    testWidgets('overrides', (t) async {
      final c = testController(mixedFixture);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var asked = 0;
      await pumpOnSurface(
        t,
        CodeText(
          controller: c,
          theme: testTheme(),
          focusNode: focus,
          onGoToLine: () => asked++,
          keys: const CodeTextKeys(
            overrides: {
              CodeKey.selectAll: null,
              CodeKey.goToLine: [SingleActivator(LogicalKeyboardKey.f6)],
            },
          ),
        ),
      );
      focus.requestFocus();
      await t.pump();
      caretAt(c, 4);
      await press(t, LogicalKeyboardKey.keyA, meta: true);
      expect(c.selection.primary.isEmpty, isTrue);
      await press(t, LogicalKeyboardKey.keyG, control: true);
      expect(asked, 0, reason: 'the default ⌃G is replaced');
      await press(t, LogicalKeyboardKey.f6);
      expect(asked, 1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }, skip: 'lane (c)');
}
