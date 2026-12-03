import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/editing.dart';
import '../support/widget/folds.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

// B-FOLD-6's read-only rows (B.8.4): a fold is one unit for moves, a
// move to a hidden offset opens it, copy holds the hidden text and a
// change from disk re-anchors without opening. The edit rows (Enter,
// Backspace and Delete at a fold, undo touching hidden text) are S4's.

const TargetPlatformVariant _both = TargetPlatformVariant({
  TargetPlatform.macOS,
  TargetPlatform.linux,
});

bool get _mac => defaultTargetPlatform == TargetPlatform.macOS;

/// A focused view of [goFolds] with its ranges, `2→5` folded.
Future<CodeTextController> _folded(WidgetTester t) async {
  final c = testController(goFolds, language: 'go');
  await pumpFocused(t, c);
  await settleWork(t);
  expect(c.fold(2), isTrue);
  await t.pump();
  return c;
}

/// The caret's line and column.
(int, int) _caret(CodeTextController c) {
  final head = c.selection.primary.head;
  final line = c.document.lineAt(head);
  return (line, head - c.document.lineStart(line));
}

void main() {
  group('B-FOLD-6', () {
    // → at a folded header's end goes to the next shown line's start, ←
    // back; ↑ ↓ skip the hidden lines; none of them opens the fold.
    testWidgets('arrows step over', (t) async {
      final c = await _folded(t);
      final d = c.document;
      caretAt(c, d.lineEnd(2));
      await press(t, LogicalKeyboardKey.arrowRight);
      expect(_caret(c), (6, 0));
      await press(t, LogicalKeyboardKey.arrowLeft);
      expect(_caret(c), (2, d.lineText(2).length));
      caretAt(c, d.lineStart(2) + 1);
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(_caret(c).$1, 6);
      await press(t, LogicalKeyboardKey.arrowUp);
      expect(_caret(c).$1, 2);
      // A word move and a line-end move from the header stay out too.
      caretAt(c, d.lineEnd(2));
      await press(t, LogicalKeyboardKey.arrowRight, alt: _mac, control: !_mac);
      expect(_caret(c).$1, 6);
      expect(c.folds.at(2), isNotNull, reason: 'never opened');
    }, variant: _both);

    // Shift and those moves across a fold take the hidden text; the
    // selection's ends never stop inside hidden lines.
    testWidgets('shift-arrows take hidden text', (t) async {
      final c = await _folded(t);
      final d = c.document;
      caretAt(c, d.lineEnd(2));
      await press(t, LogicalKeyboardKey.arrowRight, shift: true);
      expect(
        c.selection.primary.range,
        CodeRange(d.lineEnd(2), d.lineStart(6)),
      );
      expect(c.selectedText, contains('count++'));
      await press(t, LogicalKeyboardKey.arrowDown, shift: true);
      expect(d.lineAt(c.selection.primary.head), 7);
      expect(c.folds.at(2), isNotNull);
    }, variant: _both);

    // ⌥⇧↑ and ⌥⇧↓ take a fold as one paragraph: they land where ⌥↑ and
    // ⌥↓ land, with the hidden text selected.
    testWidgets('shift paragraph moves take the fold', (t) async {
      final c = await _folded(t);
      final d = c.document;
      for (final shift in [false, true]) {
        caretAt(c, d.lineStart(6));
        await press(t, LogicalKeyboardKey.arrowUp, alt: true, shift: shift);
        expect(_caret(c), (2, 0), reason: 'shift: $shift');
        caretAt(c, d.lineEnd(2));
        await press(t, LogicalKeyboardKey.arrowDown, alt: true, shift: shift);
        expect(_caret(c), (6, 1), reason: 'shift: $shift');
      }
      expect(c.selectedText, contains('count++'));
      expect(c.folds.at(2), isNotNull);
    }, variant: const TargetPlatformVariant({TargetPlatform.macOS}));
  });

  group('B-FOLD-6 (S3 view)', () {
    // A folded header whose chip takes a row of its own: ↓ goes past the
    // chip's row to the closer, ↑ back to the header; nothing opens.
    testWidgets('arrows step over a chip row', (t) async {
      final probe = testController('a');
      await pumpCode(t, probe);
      final advance = codeBox(t).rowsInView.pieces.first.layout.widthPx;
      final fill = (codeBox(t).geometry!.wrapWidth / advance).floor();
      final c = testController(
        '${'a' * (fill - 2)} {\n\tvalue()\n}\ntail',
        language: 'go',
      );
      await pumpFocused(t, c);
      await settleWork(t);
      expect(c.fold(0), isTrue);
      await t.pump();
      expect(modelOf(c).rows.displayRows(0), 2, reason: 'a chip row');
      caretAt(c, 3);
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(_caret(c).$1, 2);
      await press(t, LogicalKeyboardKey.arrowUp);
      expect(_caret(c).$1, 0);
      expect(c.folds.at(0), isNotNull);
    }, variant: _both);

    // The semantics node's moves (B.10) take a fold as one unit too.
    testWidgets('semantics moves step over', (t) async {
      final handle = t.ensureSemantics();
      final c = await _folded(t);
      final d = c.document;
      caretAt(c, d.lineEnd(2));
      await t.pump();
      final box = codeBox(t);
      final owner = box.owner!.semanticsOwner!;
      final id = box.debugSemantics!.id;
      owner.performAction(
        id,
        SemanticsAction.moveCursorForwardByCharacter,
        false,
      );
      expect(_caret(c), (6, 0));
      owner.performAction(
        id,
        SemanticsAction.moveCursorBackwardByCharacter,
        false,
      );
      expect(_caret(c), (2, d.lineText(2).length));
      expect(c.folds.at(2), isNotNull);
      handle.dispose();
    }, variant: _both);
  });

  // Rows the S1 core and S2 view already keep.
  group('B-FOLD-6', () {
    // goTo, a find's reveal and a selection the host sets on a hidden
    // line open every fold holding it.
    testWidgets('goTo, find and reveal open', (t) async {
      final c = await _folded(t);
      final d = c.document;
      c.goTo(4);
      await t.pump();
      expect(c.folds.at(2), isNull);
      expect(_caret(c), (4, 0));

      c.fold(2);
      await t.pump();
      final start = d.lineStart(4) + 1;
      c.reveal(CodeRange(start, start + 5), select: true);
      await t.pump();
      expect(c.folds.at(2), isNull);

      c.fold(2);
      await t.pump();
      c.selection = CodeSelection.caret(d.lineStart(3) + 2);
      await t.pump();
      expect(c.folds.at(2), isNull);
    }, variant: _both);

    // Copy across a fold holds the hidden text, never the chip.
    testWidgets('copy holds hidden text', (t) async {
      final copied = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      final c = await _folded(t);
      final d = c.document;
      c.selection = CodeSelection.single(
        SelectionRange(d.lineStart(2), d.lineEnd(6)),
      );
      await t.pump();
      await press(t, LogicalKeyboardKey.keyC, meta: _mac, control: !_mac);
      expect(copied, [
        'func reader() int {\n\tcount := 1\n\tcount++\n\treturn count\n}',
      ]);
      expect(c.folds.at(2), isNotNull);
    }, variant: _both);

    // A re-read from disk (the read-only view's change from disk) keeps
    // a fold folded at its moved header; the next scan re-anchors it.
    testWidgets('a merge re-anchors', (t) async {
      final c = await _folded(t);
      c.replaceAll('// one\n// two\n$goFolds');
      await t.pump();
      expect(c.folds.at(4), isNotNull, reason: 'mapped, still folded');
      await t.pump(const Duration(milliseconds: 300));
      await settleWork(t);
      expect(c.folds.at(4), isNotNull, reason: 'kept by the scan');
      expect(c.folds.blocks.single.lastHidden, 7);
    }, variant: _both);
  });

  group('B-FOLD-6 (S4 edits)', () {
    /// An editable view of [goFolds] with `2→5` folded.
    Future<CodeTextController> foldedEditable(WidgetTester t) async {
      final c = await pumpEditable(t, goFolds, language: 'go');
      await settleWork(t);
      expect(c.fold(2), isTrue);
      await t.pump();
      return c;
    }

    // Enter at a folded header's end opens the fold, then inserts (B-D9).
    testWidgets('Enter at header end opens then inserts', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final c = await foldedEditable(t);
      caretAt(c, c.document.lineEnd(2));
      await t.pump();
      await enter(t);
      expect(c.folds.isHidden(3), isFalse);
      // The header's own indent, none: no extra indent after a lone
      // opener (O2).
      expect(c.document.lineText(3), '');
      expect(c.document.lineText(4), '\tcount := 1');
    }, variant: _both);

    // Backspace at the start of the row after a fold, and Delete at a
    // header's end, open it and delete nothing on that press.
    testWidgets('Backspace and Delete open and delete nothing', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      var c = await foldedEditable(t);
      final text = c.document.text;
      caretAt(c, c.document.lineStart(6));
      await t.pump();
      await press(t, LogicalKeyboardKey.backspace);
      expect(c.document.text, text);
      expect(c.folds.isHidden(4), isFalse);

      c = await foldedEditable(t);
      caretAt(c, c.document.lineEnd(2));
      await t.pump();
      await press(t, LogicalKeyboardKey.delete);
      expect(c.document.text, text);
      expect(c.folds.isHidden(4), isFalse);
    }, variant: _both);

    // Typing on the header edits it; the fold stays.
    testWidgets('typing on the header keeps the fold', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final c = await foldedEditable(t);
      caretAt(c, c.document.lineStart(2) + 4);
      await t.pump();
      await typeText(t, 'x');
      expect(c.document.lineText(2), 'funcx reader() int {');
      expect(c.folds.isHidden(4), isTrue);
    }, variant: _both);

    // Undo or redo changing hidden text opens that fold.
    testWidgets('undo touching hidden text opens', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, goFolds, language: 'go');
      await settleWork(t);
      caretAt(c, c.document.lineEnd(4));
      await t.pump();
      await typeText(t, ' // more');
      caretAt(c, 0);
      // The typing pause rescans the fold ranges the edit touched.
      await t.pump(const Duration(milliseconds: 300));
      await settleWork(t);
      expect(c.fold(2), isTrue);
      await t.pump();
      expect(c.folds.isHidden(4), isTrue);
      c.undo();
      await t.pump();
      expect(c.document.lineText(4), '\tcount++');
      expect(c.folds.isHidden(4), isFalse);
    }, variant: _both);

    // Typing over a selection that covers a fold replaces it, and the
    // fold goes with its text.
    testWidgets('typing over a fold replaces it', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final c = await foldedEditable(t);
      final d = c.document;
      c.selection = CodeSelection.single(
        SelectionRange(d.lineStart(2), d.lineEnd(6)),
      );
      await t.pump();
      await typeText(t, 'gone');
      expect(c.document.lineText(2), 'gone');
      expect(c.folds.isEmpty, isTrue);
    }, variant: _both);
  });
}
