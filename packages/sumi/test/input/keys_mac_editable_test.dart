import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/input/key_tables.dart' show macKeys;
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/deltas.dart';
import '../support/widget/editing.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

// macOS editable, the routing half (B.9.2, B.9.3): keys go to AppKit and
// come back as selectors, which the selector table runs. The moves of the
// read-only table (B-TABLE-1's S2 half, tested by key in keys_mac_test)
// give the same caret and selection when they arrive as selectors.

/// Whether [row] is a move both modes share: ⌥↑ and ⌥↓ are the editor's
/// line move while editable (P1, keys_mac_edits_test).
bool _shared((SingleActivator, List<String>) row) =>
    !(row.$1.alt &&
        !row.$1.shift &&
        (row.$1.trigger == LogicalKeyboardKey.arrowUp ||
            row.$1.trigger == LogicalKeyboardKey.arrowDown));

String _name((SingleActivator, List<String>) row) {
  final k = row.$1;
  final mods = [
    if (k.control) '⌃',
    if (k.alt) '⌥',
    if (k.shift) '⇧',
    if (k.meta) '⌘',
  ].join();
  return '${row.$2.join(' + ')} ($mods${k.trigger.keyLabel})';
}

/// Whether flutter_test's `MacOSTestTextInputKeyHandler`, which stands in
/// for AppKit's key bindings, lacks [row]'s key: it has no ⌃⌥F, ⌃⌥B or
/// ⌥Page keys, so the test sends their selectors as AppKit would.
bool _notInTestHandler((SingleActivator, List<String>) row) {
  final k = row.$1;
  return (k.control &&
          k.alt &&
          (k.trigger == LogicalKeyboardKey.keyF ||
              k.trigger == LogicalKeyboardKey.keyB)) ||
      (k.alt &&
          (k.trigger == LogicalKeyboardKey.pageUp ||
              k.trigger == LogicalKeyboardKey.pageDown));
}

void main() {
  group('B-TABLE-1 (editable)', () {
    // Each row's key on an editable view lands where the same key does on
    // a read-only one, and changes no text.
    for (final row in macKeys.where(_shared)) {
      testWidgets(_name(row), (t) async {
        if (kIsWeb) return;
        final readOnly = testController(mixedFixture);
        await pumpFocused(t, readOnly);
        caretAt(readOnly, 60);
        await t.pump();
        await pressActivator(t, row.$1);
        final want = readOnly.selection.primary;
        final wantPixels = verticalOf(t).pixels;

        // A fresh view, so the editable one starts at the top too.
        await t.pumpWidget(const SizedBox());
        final c = await pumpEditable(t, mixedFixture, caret: 60);
        final doc = c.document;
        await pressActivator(t, row.$1);
        if (_notInTestHandler(row)) await selectors(t, row.$2);
        final got = c.selection.primary;
        expect((got.anchor, got.head), (want.anchor, want.head));
        expect(verticalOf(t).pixels, wantPixels);
        expect(c.document, same(doc));
      }, variant: onMac);
    }
  });

  group('C.4.5, Home and End', () {
    // A known difference from re_editor, whose Mac map moved the caret to
    // the line's start and end: Home and End scroll only, as in a Mac text
    // field and the read-only view (B.9.3); the caret stays.
    testWidgets('Home and End scroll only', (t) async {
      if (kIsWeb) return;
      final c = await pumpEditable(t, codeLines(400), caret: 6);
      await press(t, LogicalKeyboardKey.end);
      expect(caretOf(c), 6);
      expect(verticalOf(t).pixels, greaterThan(0));
      await press(t, LogicalKeyboardKey.home);
      expect(caretOf(c), 6);
      expect(verticalOf(t).pixels, 0);
    }, variant: onMac);
  });

  group('B-KEY-3', () {
    // Arrows, ⌃K and ⌥⌫ return skip; the editor acts on the selector the
    // test key handler sends back.
    testWidgets('through selectors', (t) async {
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'alpha beta\ngamma', caret: 6);
      final from = t.testTextInput.log.length;
      await press(t, LogicalKeyboardKey.arrowRight);
      expect(caretOf(c), 7);
      await press(t, LogicalKeyboardKey.backspace, alt: true);
      expect(c.document.text, 'alpha eta\ngamma');
      await press(t, LogicalKeyboardKey.keyK, control: true);
      expect(c.document.text, 'alpha \ngamma');
      // Each went to the engine: the handler sent its selectors.
      expect(inputCalls(t, from: from), isNotEmpty);
    }, variant: onMac);

    // A selector arriving with or without its colon is the same command.
    testWidgets('colon or not', (t) async {
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'one\ntwo', caret: 0);
      await selectors(t, ['moveDown:']);
      expect(c.document.lineAt(caretOf(c)), 1);
      await selectors(t, ['moveUp']);
      expect(c.document.lineAt(caretOf(c)), 0);
      await selectors(t, ['centerSelectionInVisibleArea']);
      expect(c.document.text, 'one\ntwo');
    }, variant: onMac);
  });

  group('B-KEY-7 (editable)', () {
    // Under a WidgetsApp ⌘↓ moves an editable view's caret to the end and
    // the view follows; ⌥⌘↓ reaches an ancestor.
    testWidgets('⌘↓ moves the caret under a WidgetsApp', (t) async {
      if (kIsWeb) return;
      final c = testController(mixedFixture, readOnly: false);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var ancestor = 0;
      await t.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF000000),
          builder: (context, _) => CallbackShortcuts(
            bindings: {
              const SingleActivator(
                LogicalKeyboardKey.arrowDown,
                meta: true,
                alt: true,
              ): () =>
                  ancestor++,
            },
            child: CodeText(
              controller: c,
              theme: testTheme(),
              focusNode: focus,
            ),
          ),
        ),
      );
      focus.requestFocus();
      await t.pump();
      await t.pump();
      await press(t, LogicalKeyboardKey.arrowDown, meta: true);
      expect(c.selection.primary.head, c.document.length);
      expect(verticalOf(t).pixels, verticalOf(t).maxScrollExtent);
      await press(t, LogicalKeyboardKey.arrowDown, meta: true, alt: true);
      expect(ancestor, 1);
    }, variant: onMac);
  });

  group('B-IME-13', () {
    // Enter through the test key handler arrives as insertNewline: on
    // macOS; it gives the same text as a "\n" delta.
    testWidgets('enter as a selector', (t) async {
      if (kIsWeb) return;
      const source = 'fn main() {\n    let x = 1;\n}';
      final byDelta = await pumpEditable(t, source);
      caretAt(byDelta, byDelta.document.lineEnd(1));
      await t.pump();
      await enter(t);
      final expected = byDelta.document.text;

      final byKey = await pumpEditable(t, source);
      caretAt(byKey, byKey.document.lineEnd(1));
      await t.pump();
      await press(t, LogicalKeyboardKey.enter);
      expect(byKey.document.text, expected);

      final bySelector = await pumpEditable(t, source);
      caretAt(bySelector, bySelector.document.lineEnd(1));
      await t.pump();
      await selectors(t, ['insertNewline:']);
      expect(bySelector.document.text, expected);
    }, variant: onMac);
  });
}
