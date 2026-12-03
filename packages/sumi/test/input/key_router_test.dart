import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/editing.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

/// The three desktops, each with its own key conventions.
const _desktops = TargetPlatformVariant({
  TargetPlatform.macOS,
  TargetPlatform.linux,
  TargetPlatform.windows,
});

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
  });

  group('B-KEY (S4)', () {
    // B-KEY-1: while composing, Escape, Enter, the four arrows, Backspace,
    // Tab, Space, ⌘Z (Ctrl+Z) and ⌥⌘[ (Ctrl+-) skip: no ancestor hears
    // them, nothing is undone or folded, and the text and caret stay, on
    // each desktop's conventions.
    testWidgets('composing guard', (t) async {
      if (kIsWeb) return;
      final mac = defaultTargetPlatform == TargetPlatform.macOS;
      final c = testController('fn a() {\n  b();\n}\nnext', readOnly: false);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final heard = <String>[];
      var dismissed = 0;
      await pumpOnSurface(
        t,
        Actions(
          actions: {
            DismissIntent: CallbackAction<DismissIntent>(
              onInvoke: (_) => dismissed++,
            ),
          },
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  heard.add('Esc'),
              const SingleActivator(LogicalKeyboardKey.enter): () =>
                  heard.add('Enter'),
              SingleActivator(
                LogicalKeyboardKey.keyZ,
                meta: mac,
                control: !mac,
              ): () =>
                  heard.add('undo'),
            },
            child: CodeText(
              controller: c,
              theme: testTheme(),
              focusNode: focus,
              onEscape: () => heard.add('onEscape'),
            ),
          ),
        ),
      );
      focus.requestFocus();
      await t.pump();
      caretAt(c, 4);
      await t.pump();
      modelOf(c).run((s) => insertText(s, 'x'));
      await t.pump();
      await settleWork(t);
      markComposing(c, const CodeRange(4, 5));
      await t.pump();
      final doc = c.document;
      final selection = c.selection;
      for (final key in [
        LogicalKeyboardKey.escape,
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.backspace,
        LogicalKeyboardKey.tab,
        LogicalKeyboardKey.space,
      ]) {
        await press(t, key);
      }
      await press(t, LogicalKeyboardKey.keyZ, meta: mac, control: !mac);
      if (mac) {
        await press(t, LogicalKeyboardKey.bracketLeft, meta: true, alt: true);
      } else {
        await press(t, LogicalKeyboardKey.minus, control: true);
      }
      expect(heard, isEmpty);
      expect(dismissed, 0);
      expect(c.document, same(doc));
      expect(c.selection, selection);
      expect(c.folds.isEmpty, isTrue);
      expect(c.isComposing, isTrue);
    }, variant: _desktops);

    // B-KEY-2's editable half: ⌃Tab, ⌃⇧Tab, ⌘S, ⌘K and ⌥⌘↑ reach an
    // ancestor's shortcuts from a focused editable view.
    testWidgets('app keys pass (editable)', (t) async {
      if (kIsWeb) return;
      final c = testController(mixedFixture, readOnly: false);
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
      final doc = c.document;
      await press(t, LogicalKeyboardKey.tab, control: true);
      await press(t, LogicalKeyboardKey.tab, control: true, shift: true);
      await press(t, LogicalKeyboardKey.keyS, meta: true);
      await press(t, LogicalKeyboardKey.keyK, meta: true);
      await press(t, LogicalKeyboardKey.arrowUp, meta: true, alt: true);
      expect(heard, ['⌃Tab', '⌃⇧Tab', '⌘S', '⌘K', '⌥⌘↑']);
      expect(c.document, same(doc));
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });

  group('B-KEY-5', () {
    // B-KEY-5: a host passThrough key (a chosen wrap key, ⌥Z here) reaches
    // the ancestor; unchosen, ⌥Z goes to the input method, which types Ω.
    testWidgets('pass through', (t) async {
      if (kIsWeb) return;
      final c = testController('ab', readOnly: false);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var wraps = 0;
      var chosen = true;
      const wrapKey = SingleActivator(LogicalKeyboardKey.keyZ, alt: true);
      await pumpOnSurface(
        t,
        CallbackShortcuts(
          bindings: {wrapKey: () => wraps++},
          child: CodeText(
            controller: c,
            theme: testTheme(),
            focusNode: focus,
            keys: CodeTextKeys(
              passThrough: (e) =>
                  chosen && wrapKey.accepts(e, HardwareKeyboard.instance),
            ),
          ),
        ),
      );
      focus.requestFocus();
      await t.pump();
      await t.pump();
      caretAt(c, 1);
      await t.pump();
      await press(t, LogicalKeyboardKey.keyZ, alt: true);
      expect(wraps, 1);
      expect(c.document.text, 'ab');
      chosen = false;
      await press(t, LogicalKeyboardKey.keyZ, alt: true);
      expect(wraps, 1, reason: 'unchosen, it skips the ancestors');
      // The input method's answer to the key.
      await typeText(t, 'Ω');
      expect(c.document.text, 'aΩb');
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });
}
