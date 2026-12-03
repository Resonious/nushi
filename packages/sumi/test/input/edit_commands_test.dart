import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/input/edit_commands.dart';
import 'package:sumi/src/input/kill_buffer.dart';
import 'package:sumi/src/input/read_only_keys.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/editing.dart';
import '../support/widget/folds.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

// B.9.3's editing commands as the routing hands them over (`runEdit`),
// apart from the keys and selectors that name them: each runs its core
// command once as one undo step, refuses while read-only or composing,
// and keeps B.8.4's fold rules.

/// Runs [command] on the one view pumped.
bool _run(WidgetTester t, CodeTextController c, EditCommand command) => runEdit(
  KeyInputs(
    context: t.element(find.byType(CodeText)),
    controller: c,
    box: () => codeBox(t),
    keys: const CodeTextKeys(),
    readOnly: c.readOnly,
    onGoToLine: null,
    onEscape: null,
  ),
  command,
);

/// One command on a text with the selection anchor..head (a caret when
/// head is null): the text and caret after.
typedef _Row = (
  EditCommand command,
  String text,
  int anchor,
  int? head,
  String after,
  int caret,
);

const List<_Row> _rows = [
  (EditCommand.deleteBackward, 'ab日本', 3, null, 'ab本', 2),
  (EditCommand.deleteBackward, '      x', 6, null, '    x', 4),
  (EditCommand.deleteBackward, 'abcd', 1, 3, 'ad', 1),
  (EditCommand.deleteForward, 'ab日本', 2, null, 'ab本', 2),
  (EditCommand.deleteDecomposing, 'xが', 2, null, 'xか', 2),
  (
    EditCommand.deleteWordBackward,
    'let alpha_beta = 1',
    14,
    null,
    'let  = 1',
    4,
  ),
  (EditCommand.deleteWordForward, 'foo_bar baz', 0, null, ' baz', 0),
  (
    EditCommand.deleteToLineStart,
    'alpha beta\ngamma',
    6,
    null,
    'beta\ngamma',
    0,
  ),
  (
    EditCommand.deleteToLineEnd,
    'alpha beta\ngamma',
    6,
    null,
    'alpha \ngamma',
    6,
  ),
  (EditCommand.kill, 'alpha beta\ngamma', 6, null, 'alpha \ngamma', 6),
  (EditCommand.transpose, 'ab日', 2, null, 'a日b', 3),
  (EditCommand.openLine, 'abcd', 2, null, 'ab\ncd', 2),
  (EditCommand.newline, '\tfoo()', 5, null, '\tfoo(\n\t\t\n\t)', 8),
  (EditCommand.indent, '\tx\n\ty', 0, 4, '\t\tx\n\t\ty', 6),
  (EditCommand.outdent, '\t\tx', 2, null, '\tx', 1),
  (EditCommand.literalTab, '    ab', 6, null, '    ab\t', 7),
  (EditCommand.toggleComment, 'a\nb', 0, null, '// a\nb', 3),
  (EditCommand.moveLinesDown, 'one\ntwo\nthree', 1, null, 'two\none\nthree', 5),
  (EditCommand.moveLinesUp, 'one\ntwo\nthree', 5, null, 'two\none\nthree', 1),
];

/// [goFolds] editable with `2→5` folded.
Future<CodeTextController> _folded(WidgetTester t) async {
  final c = await pumpEditable(t, goFolds, language: 'go');
  await settleWork(t);
  expect(c.fold(2), isTrue);
  await t.pump();
  return c;
}

void main() {
  group('runEdit', () {
    testWidgets('each command once, one undo step', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      for (final (command, text, anchor, head, after, caret) in _rows) {
        final c = await pumpEditable(t, text, language: 'go');
        c.selection = CodeSelection.single(
          SelectionRange(anchor, head ?? anchor),
        );
        await t.pump();
        expect(_run(t, c, command), isTrue, reason: command.name);
        expect(c.document.text, after, reason: command.name);
        expect(caretOf(c), caret, reason: command.name);
        c.undo();
        expect(c.document.text, text, reason: '${command.name}: one step');
      }
    });

    testWidgets('kill and yank keep the clipboard', (t) async {
      if (kIsWeb) return;
      final board = fakeClipboard(t)..text = 'on the clipboard';
      final c = await pumpEditable(t, 'keep this part\nnext', caret: 5);
      _run(t, c, EditCommand.kill);
      expect(KillBuffer.text, 'this part');
      _run(t, c, EditCommand.kill);
      expect(c.document.text, 'keep next');
      expect(KillBuffer.text, 'this part\n', reason: 'kills in a row add up');
      _run(t, c, EditCommand.yank);
      expect(c.document.text, 'keep this part\nnext');
      expect(board.writes, isEmpty);
      // At the document's end there is nothing to kill.
      caretAt(c, c.document.length);
      expect(_run(t, c, EditCommand.kill), isTrue);
      expect(KillBuffer.text, 'this part\n');
      // A kill after something else replaces the buffer.
      caretAt(c, 0);
      _run(t, c, EditCommand.kill);
      expect(KillBuffer.text, 'keep this part');
    });

    testWidgets('undo, redo, cut and paste', (t) async {
      if (kIsWeb) return;
      final board = fakeClipboard(t);
      final c = await pumpEditable(t, 'abc def', caret: 3);
      _run(t, c, EditCommand.literalTab);
      _run(t, c, EditCommand.undo);
      expect(c.document.text, 'abc def');
      _run(t, c, EditCommand.redo);
      expect(c.document.text, 'abc\t def');
      c.selection = const CodeSelection.single(SelectionRange(0, 3));
      _run(t, c, EditCommand.cut);
      expect(c.document.text, '\t def');
      await t.pump();
      expect(board.writes, ['abc']);
      caretAt(c, c.document.length);
      _run(t, c, EditCommand.paste);
      await t.pump();
      expect(c.document.text, '\t defabc');
    });

    testWidgets('refused while read-only or composing', (t) async {
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'abc', caret: 2);
      c.readOnly = true;
      await t.pump();
      for (final command in EditCommand.values) {
        expect(_run(t, c, command), isFalse, reason: command.name);
      }
      c.readOnly = false;
      await t.pump();
      markComposing(c, const CodeRange(0, 1));
      for (final command in EditCommand.values) {
        expect(_run(t, c, command), isFalse, reason: command.name);
      }
      expect(c.document.text, 'abc');
      expect(c.canUndo, isFalse);
    });
  });

  group('B-FOLD-6 (runEdit)', () {
    // A delete back from the start of the row after a fold, or forward
    // from a folded header's end, opens it and deletes nothing.
    testWidgets('deletes at a fold open it', (t) async {
      if (kIsWeb) return;
      for (final command in [
        EditCommand.deleteBackward,
        EditCommand.deleteDecomposing,
        EditCommand.deleteWordBackward,
        EditCommand.deleteToLineStart,
      ]) {
        final c = await _folded(t);
        caretAt(c, c.document.lineStart(6));
        expect(_run(t, c, command), isTrue);
        expect(c.document.text, goFolds, reason: command.name);
        expect(c.folds.isEmpty, isTrue, reason: command.name);
        expect(c.canUndo, isFalse, reason: command.name);
      }
      for (final command in [
        EditCommand.deleteForward,
        EditCommand.deleteWordForward,
        EditCommand.deleteToLineEnd,
        EditCommand.kill,
      ]) {
        final c = await _folded(t);
        caretAt(c, c.document.lineEnd(2));
        expect(_run(t, c, command), isTrue);
        expect(c.document.text, goFolds, reason: command.name);
        expect(c.folds.isEmpty, isTrue, reason: command.name);
      }
    });

    // Elsewhere the fold stays: Backspace on the header and Delete at the
    // row after the fold edit the shown text.
    testWidgets('deletes beside a fold keep it', (t) async {
      if (kIsWeb) return;
      final c = await _folded(t);
      caretAt(c, c.document.lineEnd(2));
      _run(t, c, EditCommand.deleteBackward);
      expect(c.document.lineText(2), 'func reader() int ');
      expect(c.folds.isHidden(4), isTrue);
      caretAt(c, c.document.lineStart(6));
      _run(t, c, EditCommand.deleteForward);
      expect(c.document.lineText(6), '');
      expect(c.folds.isHidden(4), isTrue);
    });

    // Return and an opened line at a folded header's end open the fold
    // first (B-D9); the new line is shown.
    testWidgets('breaks at a header end open it', (t) async {
      if (kIsWeb) return;
      for (final command in [EditCommand.newline, EditCommand.openLine]) {
        final c = await _folded(t);
        caretAt(c, c.document.lineEnd(2));
        _run(t, c, command);
        expect(c.folds.isEmpty, isTrue, reason: command.name);
        expect(c.document.lineText(4), '\tcount := 1', reason: command.name);
      }
    });

    // A line move takes a folded block as one unit and keeps it folded,
    // as VS Code and JetBrains do: the line next to it swaps with the
    // whole block, and the block on the caret's folded header moves whole.
    testWidgets('a line move takes a folded block whole', (t) async {
      if (kIsWeb) return;
      final c = await _folded(t);
      final lines = goFolds.split('\n');
      caretAt(c, c.document.lineStart(6));
      _run(t, c, EditCommand.moveLinesUp);
      expect(c.document.lineText(2), '}');
      expect(c.document.lineText(3), lines[2]);
      expect(c.document.lineText(4), lines[3]);
      expect(c.document.lineAt(caretOf(c)), 2);
      expect(c.folds.at(3)?.lastHidden, 6);
      c.undo();
      expect(c.document.text, goFolds);

      // ⌥↑ on the folded header: the block moves above the blank line.
      final h = await _folded(t);
      caretAt(h, h.document.lineStart(2));
      _run(t, h, EditCommand.moveLinesUp);
      expect(h.document.lineText(1), lines[2]);
      expect(h.document.lineText(2), lines[3]);
      expect(h.document.lineText(5), '');
      expect(h.folds.at(1)?.lastHidden, 4);
      expect(h.document.lineAt(caretOf(h)), 1);
      // ⌥↓ takes it back down, still folded.
      _run(t, h, EditCommand.moveLinesDown);
      expect(h.document.text, goFolds);
      expect(h.folds.at(2)?.lastHidden, 5);

      // ⌥↓ on the line above a folded block swaps it with the whole block.
      final above = await _folded(t);
      caretAt(above, above.document.lineStart(1));
      _run(t, above, EditCommand.moveLinesDown);
      expect(above.document.lineText(1), lines[2]);
      expect(above.document.lineText(4), lines[5]);
      expect(above.document.lineText(5), '');
      expect(above.folds.at(1)?.lastHidden, 4);
      expect(above.document.lineAt(caretOf(above)), 5);
    });
  });
}
