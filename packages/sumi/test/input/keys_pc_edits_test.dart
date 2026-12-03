import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/editing.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

// Linux and Windows editable, the editing rows of B.9.3's table, handled
// in Dart by key (B.9.2 step 6): the platforms' own conventions, Ctrl
// for the command key, Ctrl+Backspace a word and Ctrl+Shift+Backspace
// the line's start (P1, B-KEY-8, B-TABLE-2, B-TABLE-7).

const TargetPlatformVariant _pc = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
});

/// [key] on a view of [text] with the selection [anchor]..[head] gives
/// [after] with the caret at [caret], undone in one step.
Future<void> _edit(
  WidgetTester t,
  String text,
  int anchor,
  LogicalKeyboardKey key,
  String after,
  int caret, {
  int? head,
  bool control = false,
  bool shift = false,
  bool alt = false,
}) async {
  final c = await pumpEditable(t, text, language: 'go');
  c.selection = CodeSelection.single(SelectionRange(anchor, head ?? anchor));
  await t.pump();
  await press(t, key, control: control, shift: shift, alt: alt);
  expect(c.document.text, after);
  expect(caretOf(c), caret);
  if (after != text) {
    c.undo();
    expect(c.document.text, text, reason: 'one undo step');
  }
}

void main() {
  group('B-KEY-8', () {
    testWidgets('Ctrl+Backspace deletes a word', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      await _edit(
        t,
        'let alpha_beta = 1',
        14,
        LogicalKeyboardKey.backspace,
        'let  = 1',
        4,
        control: true,
      );
      await _edit(
        t,
        'foo bar',
        0,
        LogicalKeyboardKey.delete,
        ' bar',
        0,
        control: true,
      );
    }, variant: _pc);

    testWidgets('Ctrl+Shift+Backspace deletes to the line start', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      await _edit(
        t,
        'alpha beta\ngamma',
        6,
        LogicalKeyboardKey.backspace,
        'beta\ngamma',
        0,
        control: true,
        shift: true,
      );
      await _edit(
        t,
        'alpha beta\ngamma',
        6,
        LogicalKeyboardKey.delete,
        'alpha \ngamma',
        6,
        control: true,
        shift: true,
      );
    }, variant: _pc);
  });

  group('B-TABLE-2 (edits)', () {
    testWidgets('Backspace and Delete', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      await _edit(t, 'ab日本', 3, LogicalKeyboardKey.backspace, 'ab本', 2);
      await _edit(t, 'ab日本', 2, LogicalKeyboardKey.delete, 'ab本', 2);
      await _edit(t, 'abcd', 1, LogicalKeyboardKey.backspace, 'ad', 1, head: 3);
    }, variant: _pc);

    testWidgets('Tab and Shift+Tab', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      await _edit(t, '\tx\n\ty', 0, LogicalKeyboardKey.tab, '\t\tx\n\ty', 1);
      await _edit(t, '\t\tx', 2, LogicalKeyboardKey.tab, '\tx', 1, shift: true);
    }, variant: _pc);

    testWidgets('Ctrl+/ toggles a comment', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      await _edit(
        t,
        'a\nb',
        0,
        LogicalKeyboardKey.slash,
        '// a\nb',
        3,
        control: true,
      );
    }, variant: _pc);

    testWidgets('undo, redo, cut and paste', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final board = fakeClipboard(t);
      final c = await pumpEditable(t, 'abc def', caret: 3);
      await typeText(t, 'X');
      await press(t, LogicalKeyboardKey.keyZ, control: true);
      expect(c.document.text, 'abc def');
      await press(t, LogicalKeyboardKey.keyZ, control: true, shift: true);
      expect(c.document.text, 'abcX def');
      await press(t, LogicalKeyboardKey.keyZ, control: true);
      await press(t, LogicalKeyboardKey.keyY, control: true);
      expect(c.document.text, 'abcX def');
      c.selection = const CodeSelection.single(SelectionRange(0, 3));
      await t.pump();
      await press(t, LogicalKeyboardKey.keyX, control: true);
      expect(c.document.text, 'X def');
      c.selection = const CodeSelection.single(SelectionRange(0, 1));
      await t.pump();
      await press(t, LogicalKeyboardKey.delete, shift: true);
      expect(c.document.text, ' def');
      expect(board.writes, ['abc', 'X']);
      caretAt(c, c.document.length);
      await t.pump();
      await press(t, LogicalKeyboardKey.keyV, control: true);
      expect(c.document.text, ' defX');
      await press(t, LogicalKeyboardKey.insert, shift: true);
      expect(c.document.text, ' defXX');
    }, variant: _pc);
  });

  group('C.4.5, Ctrl+T', () {
    // A known difference: re_editor transposed on Ctrl+T on Linux and
    // Windows, but B.9.3's table has no such row and Ctrl+T is the app's
    // New terminal there (every other Ctrl key passes): it reaches the
    // ancestor and the text is untouched. ⌃T still transposes on macOS.
    testWidgets('Ctrl+T passes to the app', (t) async {
      if (kIsWeb) return;
      final c = testController('xy', readOnly: false);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var heard = 0;
      await pumpOnSurface(
        t,
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyT, control: true): () =>
                heard++,
          },
          child: CodeText(controller: c, theme: testTheme(), focusNode: focus),
        ),
      );
      focus.requestFocus();
      await t.pump();
      caretAt(c, 1);
      await t.pump();
      await press(t, LogicalKeyboardKey.keyT, control: true);
      expect(heard, 1);
      expect(c.document.text, 'xy');
    }, variant: _pc);
  });

  group('B-TABLE-7', () {
    // Alt+↑ Alt+↓ move the caret's line and a three-line selection, one
    // undo step each, nothing at the edges; Ctrl+Shift+Backspace and
    // Ctrl+Shift+Delete reach the logical line's edges on a wrapped line.
    testWidgets('line move and line delete', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'a\nb\nc\nd\ne', caret: 2);
      await press(t, LogicalKeyboardKey.arrowDown, alt: true);
      expect(c.document.text, 'a\nc\nb\nd\ne');
      c.undo();
      expect(c.document.text, 'a\nb\nc\nd\ne');
      c.selection = const CodeSelection.single(SelectionRange(2, 7));
      await t.pump();
      await press(t, LogicalKeyboardKey.arrowUp, alt: true);
      expect(c.document.text, 'b\nc\nd\na\ne');
      expect(c.selection.primary.range, const CodeRange(0, 5));
      await press(t, LogicalKeyboardKey.arrowUp, alt: true);
      expect(c.document.text, 'b\nc\nd\na\ne', reason: 'at the top');

      final long = '${'word ' * 400}end';
      final w = await pumpEditable(t, '$long\nnext', caret: 1500);
      await press(t, LogicalKeyboardKey.backspace, control: true, shift: true);
      expect(w.document.lineText(0), long.substring(1500));
      await press(t, LogicalKeyboardKey.delete, control: true, shift: true);
      expect(w.document.text, '\nnext');
    }, variant: _pc);
  });
}
