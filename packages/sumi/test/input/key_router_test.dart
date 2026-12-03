import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-KEY-2', () {
    // The app's keys reach an ancestor's shortcuts from a focused
    // read-only editor: ⌃Tab, ⌃⇧Tab, ⌘S, ⌘K, ⌥⌘↑.
    testWidgets('app keys pass', (t) async {
      final c = testController(mixedFixture);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final heard = <String>[];
      await pumpOnSurface(
        t,
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.tab, control: true): () =>
                heard.add('⌃Tab'),
            const SingleActivator(
              LogicalKeyboardKey.tab,
              control: true,
              shift: true,
            ): () =>
                heard.add('⌃⇧Tab'),
            const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () =>
                heard.add('⌘S'),
            const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
                heard.add('⌘K'),
            const SingleActivator(
              LogicalKeyboardKey.arrowUp,
              meta: true,
              alt: true,
            ): () =>
                heard.add('⌥⌘↑'),
          },
          child: CodeText(controller: c, theme: testTheme(), focusNode: focus),
        ),
      );
      focus.requestFocus();
      await t.pump();
      await press(t, LogicalKeyboardKey.tab, control: true);
      await press(t, LogicalKeyboardKey.tab, control: true, shift: true);
      await press(t, LogicalKeyboardKey.keyS, meta: true);
      await press(t, LogicalKeyboardKey.keyK, meta: true);
      await press(t, LogicalKeyboardKey.arrowUp, meta: true, alt: true);
      expect(heard, ['⌃Tab', '⌃⇧Tab', '⌘S', '⌘K', '⌥⌘↑']);
      expect(focus.hasFocus, isTrue);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }, skip: 'lane (c)');
}
