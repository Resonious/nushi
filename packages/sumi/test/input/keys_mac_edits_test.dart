import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/deltas.dart';
import '../support/widget/editing.dart';
import '../support/widget/keys.dart';

// macOS editable, the editing half of B.9.3: each editing selector and
// the editor's own keys do their command once, on a mixed fixture.

/// One editing row: the selectors AppKit sends (or the key, for the
/// editor's own keys), where the caret starts (a selection when `head`
/// is given), and the text and caret after.
typedef _Edit = ({
  String name,
  String text,
  int anchor,
  int? head,
  Future<void> Function(WidgetTester t) act,
  String after,
  int caret,
});

_Edit _sel(
  String name,
  String text,
  int anchor,
  String after,
  int caret, {
  int? head,
}) => (
  name: name,
  text: text,
  anchor: anchor,
  head: head,
  act: (t) => selectors(t, [name]),
  after: after,
  caret: caret,
);

_Edit _key(
  String name,
  LogicalKeyboardKey key,
  String text,
  int anchor,
  String after,
  int caret, {
  int? head,
  bool meta = false,
  bool control = false,
  bool alt = false,
  bool shift = false,
}) => (
  name: name,
  text: text,
  anchor: anchor,
  head: head,
  act: (t) =>
      press(t, key, meta: meta, control: control, alt: alt, shift: shift),
  after: after,
  caret: caret,
);

final List<_Edit> _edits = [
  _sel('deleteBackward:', 'ab日本', 3, 'ab本', 2),
  _sel('deleteBackward:', 'a👩‍💻b', 6, 'ab', 1),
  _sel('deleteForward:', 'ab日本', 2, 'ab本', 2),
  _sel('deleteBackwardByDecomposingPreviousCharacter:', 'xが', 2, 'xか', 2),
  _sel('deleteWordBackward:', 'let alpha_beta = 1', 14, 'let  = 1', 4),
  _sel('deleteWordForward:', 'foo_bar baz', 0, ' baz', 0),
  _sel('deleteToBeginningOfLine:', 'alpha beta\ngamma', 6, 'beta\ngamma', 0),
  _sel('deleteToEndOfParagraph:', 'alpha beta\ngamma', 6, 'alpha \ngamma', 6),
  _sel('transpose:', 'ab日', 2, 'a日b', 3),
  _sel('insertTab:', '\tx\n\ty', 0, '\t\tx\n\ty', 1),
  _sel('insertBacktab:', '\t\tx', 2, '\tx', 1),
  _sel('insertNewline:', '\tfoo', 4, '\tfoo\n\t', 6),
  _key('⌃H', LogicalKeyboardKey.keyH, 'abc', 2, 'ac', 1, control: true),
  _key('⌃D', LogicalKeyboardKey.keyD, 'abc', 1, 'ac', 1, control: true),
  _key('⌥⌫', LogicalKeyboardKey.backspace, 'foo bar', 7, 'foo ', 4, alt: true),
  _key('⌥⌦', LogicalKeyboardKey.delete, 'foo bar', 0, ' bar', 0, alt: true),
  _key('⌃⌫', LogicalKeyboardKey.backspace, 'é', 1, 'e', 1, control: true),
  _key('⌃T', LogicalKeyboardKey.keyT, 'xy', 1, 'yx', 2, control: true),
  _key('⇥', LogicalKeyboardKey.tab, '\tx', 0, '\t\tx', 1),
  _key('⇧⇥', LogicalKeyboardKey.tab, '\t\tx', 2, '\tx', 1, shift: true),
  _key('⌘/', LogicalKeyboardKey.slash, 'a\nb', 0, '// a\nb', 3, meta: true),
  _key(
    '⌘⌫ (line delete back)',
    LogicalKeyboardKey.backspace,
    'alpha beta\ngamma',
    6,
    'beta\ngamma',
    0,
    meta: true,
  ),
  _key(
    '⌘⌦ (line delete forward)',
    LogicalKeyboardKey.delete,
    'alpha beta\ngamma',
    6,
    'alpha \ngamma',
    6,
    meta: true,
  ),
];

void main() {
  group('B-TABLE-1 (editable edits)', () {
    for (final e in _edits) {
      testWidgets(e.name, (t) async {
        // The web reads only (decision 4).
        if (kIsWeb) return;
        final c = await pumpEditable(t, e.text, language: 'go');
        c.selection = CodeSelection.single(
          SelectionRange(e.anchor, e.head ?? e.anchor),
        );
        await t.pump();
        await e.act(t);
        expect(c.document.text, e.after);
        expect(caretOf(c), e.caret);
        if (e.after != e.text) {
          c.undo();
          expect(c.document.text, e.text, reason: 'one undo step');
        }
      }, variant: onMac);
    }

    // ⌘Z, ⇧⌘Z, ⌘X, ⌘V: the editor's own, by key.
    testWidgets('undo, redo, cut and paste keys', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final board = fakeClipboard(t);
      final c = await pumpEditable(t, 'abc def', caret: 3);
      await typeText(t, 'X');
      await press(t, LogicalKeyboardKey.keyZ, meta: true);
      expect(c.document.text, 'abc def');
      await press(t, LogicalKeyboardKey.keyZ, meta: true, shift: true);
      expect(c.document.text, 'abcX def');
      c.selection = const CodeSelection.single(SelectionRange(0, 3));
      await t.pump();
      await press(t, LogicalKeyboardKey.keyX, meta: true);
      expect(c.document.text, 'X def');
      expect(board.writes, ['abc']);
      caretAt(c, c.document.length);
      await t.pump();
      await press(t, LogicalKeyboardKey.keyV, meta: true);
      expect(c.document.text, 'X defabc');
    }, variant: onMac);
  });

  group('B-TABLE-3', () {
    // ⌃K then ⌃Y restores the killed text; the clipboard is untouched;
    // the selectors work without their colon too.
    testWidgets('kill and yank', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final board = fakeClipboard(t)..text = 'on the clipboard';
      final c = await pumpEditable(t, 'keep this part\nnext', caret: 5);
      await press(t, LogicalKeyboardKey.keyK, control: true);
      expect(c.document.text, 'keep \nnext');
      await press(t, LogicalKeyboardKey.keyY, control: true);
      expect(c.document.text, 'keep this part\nnext');
      expect(board.writes, isEmpty);
      expect(board.text, 'on the clipboard');
      // At the line's end ⌃K kills the break.
      caretAt(c, 14);
      await t.pump();
      await selectors(t, ['deleteToEndOfParagraph']);
      expect(c.document.text, 'keep this partnext');
      await selectors(t, ['centerSelectionInVisibleArea']);
      expect(c.document.text, 'keep this partnext');
      await press(t, LogicalKeyboardKey.keyY, control: true);
      expect(c.document.text, 'keep this part\nnext');
    }, variant: onMac);

    // Kills in a row add to the kill buffer, as NSTextView's and Emacs's
    // do: ⌃K ⌃K ⌃Y puts back the line and its break. Anything between
    // starts a new kill.
    testWidgets('kills in a row add up', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'ab\ncd', caret: 0);
      await press(t, LogicalKeyboardKey.keyK, control: true);
      await press(t, LogicalKeyboardKey.keyK, control: true);
      expect(c.document.text, 'cd');
      await press(t, LogicalKeyboardKey.keyY, control: true);
      expect(c.document.text, 'ab\ncd');
      caretAt(c, 3);
      await t.pump();
      await press(t, LogicalKeyboardKey.keyK, control: true);
      await press(t, LogicalKeyboardKey.keyY, control: true);
      await press(t, LogicalKeyboardKey.keyY, control: true);
      expect(c.document.text, 'ab\ncdcd');
    }, variant: onMac);
  });

  group('B-TABLE-6', () {
    // Not composing, ⌥⇥, ⌥⏎, ⌃⏎, ⌃O and ⌃Y insert once, also when
    // AppKit's own delta for the same key-down arrives after it.
    testWidgets('no double insert', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, '    ab', caret: 6);
      Future<void> withEcho(
        LogicalKeyboardKey key,
        String echo, {
        bool alt = false,
        bool control = false,
      }) async {
        final held = alt
            ? LogicalKeyboardKey.altLeft
            : LogicalKeyboardKey.controlLeft;
        await t.sendKeyDownEvent(held);
        await t.sendKeyDownEvent(key);
        // AppKit's insertText: for the same key-down, before its key-up.
        final v = lastSent(t);
        await sendDeltas(t, [
          TextEditingDeltaInsertion(
            oldText: v.text,
            textInserted: echo,
            insertionOffset: v.selection.start,
            selection: TextSelection.collapsed(
              offset: v.selection.start + echo.length,
            ),
            composing: TextRange.empty,
          ),
        ]);
        await t.sendKeyUpEvent(key);
        await t.sendKeyUpEvent(held);
        await t.pump();
      }

      await withEcho(LogicalKeyboardKey.tab, '\t', alt: true);
      expect(c.document.text, '    ab\t');
      await withEcho(LogicalKeyboardKey.enter, '\n', alt: true);
      expect(c.document.text, '    ab\t\n    ');
      await withEcho(LogicalKeyboardKey.enter, '\n', control: true);
      expect(c.document.lineCount, 3);
      caretAt(c, 2);
      await t.pump();
      await withEcho(LogicalKeyboardKey.keyO, '\n', control: true);
      expect(c.document.lineText(0), '  ');
      expect(c.document.lineCount, 4);
      expect(caretOf(c), 2, reason: '⌃O leaves the caret before the break');
      await press(t, LogicalKeyboardKey.keyK, control: true);
      final killed = c.document.text;
      await withEcho(LogicalKeyboardKey.keyY, '\n', control: true);
      expect(c.document.lineCount, killed.split('\n').length + 1);
    }, variant: onMac);
  });

  group('B-TABLE-6, no echo', () {
    // AppKit sends no echo for a key the editor took (the key never
    // reaches it), so text that arrives later with no key-down of its own
    // (the emoji picker, the Character Viewer, dictation) is applied.
    testWidgets('text after a taken key with no echo is kept', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'ab', caret: 2);
      await press(t, LogicalKeyboardKey.enter, control: true);
      expect(c.document.text, 'ab\n');
      await typeText(t, '🙂');
      expect(c.document.text, 'ab\n🙂');

      caretAt(c, 2);
      await t.pump();
      await press(t, LogicalKeyboardKey.tab, alt: true);
      expect(c.document.text, 'ab\t\n🙂');
      await compose(t, 'hello');
      expect(c.document.text, 'ab\thello\n🙂');
      expect(c.isComposing, isTrue);
      await commit(t, 'hello');

      await press(t, LogicalKeyboardKey.tab, alt: true);
      await typeText(t, 'x');
      expect(c.document.text, 'ab\thello\tx\n🙂');
    }, variant: onMac);

    // Even a delta with the echo's text is applied once the key is up: an
    // echo belongs to its key-down.
    testWidgets('the same text after the key-up is kept', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'ab', caret: 2);
      await press(t, LogicalKeyboardKey.tab, alt: true);
      await typeText(t, '\t');
      expect(c.document.text, 'ab\t\t');
    }, variant: onMac);
  });

  group('B-TABLE-7', () {
    // ⌥↑ ⌥↓ move the caret's line and a three-line selection, one undo
    // step each, nothing at the edges; read-only they stay paragraph
    // moves; ⌘⌫ ⌘⌦ delete to the logical line's edge on a wrapped line.
    testWidgets('line move and line delete', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'a\nb\nc\nd\ne', caret: 2);
      await press(t, LogicalKeyboardKey.arrowDown, alt: true);
      expect(c.document.text, 'a\nc\nb\nd\ne');
      expect(c.document.lineAt(caretOf(c)), 2);
      c.undo();
      expect(c.document.text, 'a\nb\nc\nd\ne');
      c.selection = const CodeSelection.single(SelectionRange(2, 7));
      await t.pump();
      await press(t, LogicalKeyboardKey.arrowUp, alt: true);
      expect(c.document.text, 'b\nc\nd\na\ne');
      expect(c.selection.primary.range, const CodeRange(0, 5));
      await press(t, LogicalKeyboardKey.arrowUp, alt: true);
      expect(c.document.text, 'b\nc\nd\na\ne', reason: 'at the top');
      c.readOnly = true;
      await t.pump();
      caretAt(c, 1);
      await t.pump();
      await press(t, LogicalKeyboardKey.arrowDown, alt: true);
      expect(c.document.text, 'b\nc\nd\na\ne');
      expect(caretOf(c), 3, reason: 'read-only: the paragraph move');

      final long = '${'word ' * 400}end';
      final w = await pumpEditable(t, '$long\nnext', caret: 1500);
      await press(t, LogicalKeyboardKey.backspace, meta: true);
      expect(w.document.lineText(0), long.substring(1500));
      await press(t, LogicalKeyboardKey.delete, meta: true);
      expect(w.document.text, '\nnext');
    }, variant: onMac);
  });
}
