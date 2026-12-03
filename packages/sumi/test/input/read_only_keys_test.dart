import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

void main() {
  group('read-only keys', () {
    // B-SEL-5: read-only and focused, the caret shows and ← moves it.
    testWidgets('caret moves', (t) async {
      final c = testController(mixedFixture);
      await pumpFocused(t, c);
      caretAt(c, 3);
      await press(t, LogicalKeyboardKey.arrowLeft);
      expect(c.selection.primary.head, 2);
      expect(codeBox(t).focused, isTrue);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    // B-TABLE-5: ⌫, ⌘X, ⌘V, ⌘Z and ⇥ change nothing; ⇥ moves focus.
    testWidgets('no edits', (t) async {
      final c = testController(mixedFixture);
      final editor = FocusNode();
      final next = FocusNode();
      addTearDown(editor.dispose);
      addTearDown(next.dispose);
      await pumpOnSurface(
        t,
        FocusTraversalGroup(
          child: Column(
            children: [
              Expanded(
                child: CodeText(
                  controller: c,
                  theme: testTheme(),
                  focusNode: editor,
                ),
              ),
              Focus(focusNode: next, child: const SizedBox(height: 20)),
            ],
          ),
        ),
      );
      editor.requestFocus();
      await t.pump();
      caretAt(c, 4);
      final doc = c.document;
      await press(t, LogicalKeyboardKey.backspace);
      await press(t, LogicalKeyboardKey.keyX, meta: true);
      await press(t, LogicalKeyboardKey.keyV, meta: true);
      await press(t, LogicalKeyboardKey.keyZ, meta: true);
      expect(c.document, same(doc));
      expect(c.canUndo, isFalse);
      await press(t, LogicalKeyboardKey.tab);
      expect(c.document, same(doc));
      expect(next.hasFocus, isTrue);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }, skip: 'lane (c)');
}
