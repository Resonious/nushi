import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/deltas.dart';
import '../support/widget/editing.dart';
import '../support/widget/fakes.dart';
import '../support/widget/paint.dart';
import '../support/widget/surface.dart';

// Composition through the real client path (B.9.1, research-testing 2.2):
// marked text, its commit, its cancel, and what may and may not reach the
// engine while it is open.

void main() {
  group('B-IME-3', () {
    // に, にほ, にほん, then 日本: the text and caret after each step; the
    // commit is one undo step.
    testWidgets('compose and commit', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'ab\ncd', caret: 1);
      await compose(t, 'に');
      expect(c.document.text, 'aにb\ncd');
      expect(c.composing, const CodeRange(1, 2));
      expect(c.isComposing, isTrue);
      await compose(t, 'にほ');
      expect(c.document.text, 'aにほb\ncd');
      expect(caretOf(c), 3);
      await compose(t, 'にほん');
      expect(c.document.text, 'aにほんb\ncd');
      expect(c.composing, const CodeRange(1, 4));
      await commit(t, '日本');
      expect(c.document.text, 'a日本b\ncd');
      expect(caretOf(c), 3);
      expect(c.isComposing, isFalse);
      expect(c.composing, isNull);
      c.undo();
      expect(c.document.text, 'ab\ncd');
      expect(c.canUndo, isFalse);
    }, variant: macAndLinux);
  });

  group('B-IME-4', () {
    // A composition cancelled to nothing leaves the text as it was, with
    // nothing to undo.
    testWidgets('cancel', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'ab', caret: 1);
      await compose(t, 'か');
      await compose(t, 'かな');
      await cancelCompose(t);
      expect(c.document.text, 'ab');
      expect(caretOf(c), 1);
      expect(c.isComposing, isFalse);
      expect(c.canUndo, isFalse);
    }, variant: macAndLinux);
  });

  group('B-IME-5', () {
    // While composing nothing sends setEditingState: not a merge below,
    // not a highlight landing, not a scroll.
    testWidgets('never reset while composing', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final lines = [for (var i = 0; i < 200; i++) 'row $i'];
      final c = await pumpEditable(
        t,
        lines.join('\n'),
        caret: 2,
        syntax: oneSpan,
        language: 'plain',
      );
      await compose(t, 'に');
      final from = t.testTextInput.log.length;
      // A merge waits (CM3), so the host holds it; the view scrolls and
      // spans land meanwhile.
      expect(
        () => c.replaceAll('changed\n${lines.join('\n')}'),
        throwsStateError,
      );
      verticalOf(t).jumpTo(500);
      await t.pump();
      await settleWork(t);
      await t.pump(const Duration(seconds: 1));
      expect(sentStates(t, from: from), isEmpty);
      await commit(t, '日');
      expect(c.isComposing, isFalse);
    }, variant: macAndLinux);
  });

  group('B.9.1, a re-read on commit', () {
    // A host's held re-read lands while the commit is dispatched (its
    // composingListenable fires inside the dispatch): the engine is sent
    // the window again, so the next delta applies to text it saw.
    testWidgets('the window goes again after the batch', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'ab\ncd', caret: 4);
      void reread() {
        if (!c.isComposing) c.replaceAll('ab\nX日d');
      }

      await compose(t, 'に');
      c.composingListenable.addListener(reread);
      addTearDown(() => c.composingListenable.removeListener(reread));
      final from = t.testTextInput.log.length;
      await commit(t, '日');
      expect(c.document.text, 'ab\nX日d');
      final sent = sentStates(t, from: from);
      expect(sent, hasLength(1));
      expect(sent.single.text, 'X日d');
      await typeText(t, 'y');
      expect(c.document.text, 'ab\nX日yd');
    }, variant: macAndLinux);
  });

  group('B-IME-8', () {
    // The accent popup's shape: a replacement of the character before the
    // caret while nothing composes replaces it.
    testWidgets('replace before caret', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'cafe\nx', caret: 4);
      final w = lastSent(t);
      await sendDeltas(t, [
        TextEditingDeltaReplacement(
          oldText: w.text,
          replacementText: 'é',
          replacedRange: const TextRange(start: 3, end: 4),
          selection: const TextSelection.collapsed(offset: 4),
          composing: TextRange.empty,
        ),
      ]);
      expect(c.document.text, 'café\nx');
      expect(caretOf(c), 4);
      c.undo();
      expect(c.document.text, 'cafe\nx');
    }, variant: macAndLinux);
  });

  group('B-MOUSE-8', () {
    // macOS: a click on another line while composing commits the marked
    // text as one undo step, sends one setEditingState with composing
    // (-1, -1), and moves the caret (B-D20, a known difference, C.4.5).
    testWidgets('a click while composing commits and moves (macOS)', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'ab\ncd\nef', caret: 1);
      await compose(t, 'にほ');
      final from = t.testTextInput.log.length;
      final box = codeBox(t);
      final at = box.localToGlobal(Offset(box.size.width / 2, 17.0 * 2.5));
      await t.tapAt(at, kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 500));
      expect(c.document.text, 'aにほb\ncd\nef');
      expect(c.isComposing, isFalse);
      expect(c.document.lineAt(caretOf(c)), 2);
      final sent = sentStates(t, from: from);
      // One send ends the composition on its own line; the move to
      // another line then sends that line's window, as any caret move the
      // input method did not make does.
      expect(sent.map((v) => v.text), ['aにほb', 'ef']);
      expect(sent.every((v) => v.composing == TextRange.empty), isTrue);
      c.undo();
      expect(c.document.text, 'ab\ncd\nef');
    }, variant: onMac);

    // Linux and Windows have no reset path: the press is ignored.
    testWidgets('a press while composing is ignored (Linux)', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'ab\ncd\nef', caret: 1);
      await compose(t, 'にほ');
      final box = codeBox(t);
      final at = box.localToGlobal(Offset(box.size.width / 2, 17.0 * 2.5));
      await t.tapAt(at, kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 500));
      expect(c.isComposing, isTrue);
      expect(caretOf(c), 3);
      await commit(t, '日本');
      expect(c.document.text, 'a日本b\ncd\nef');
    }, variant: onLinux);
  });

  group('FX21', () {
    // The marked text is underlined, with no composing colour set in the
    // text's ink, one rect a row at the bottom of its boxes, and only
    // while composing.
    testWidgets('the composing underline', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final ink = testText.color!;
      await pumpEditable(t, 'ab\ncd', caret: 1);
      await compose(t, 'にほん');
      final lines = rectsIn(recordPaint(t), ink);
      expect(lines, hasLength(1));
      final line = lines.single;
      expect(line.height, 1);
      expect(line.bottom, 17);
      expect(line.width, greaterThan(0));
      await commit(t, '日本');
      expect(rectsIn(recordPaint(t), ink), isEmpty);
    }, variant: macAndLinux);
  });

  group('composing guard', () {
    // While marked text is open, a selector AppKit forwards acts on
    // nothing: Return, Escape, Backspace and the arrows are the input
    // method's (ruling 2026-12-03).
    testWidgets('selectors act on nothing while composing', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'ab\ncd', caret: 1);
      await compose(t, 'にほ');
      final text = c.document.text;
      final selection = c.selection;
      await selectors(t, [
        'insertNewline:',
        'cancelOperation:',
        'deleteBackward:',
        'moveLeft:',
        'moveDown:',
      ]);
      expect(c.document.text, text);
      expect(c.selection, selection);
      expect(c.isComposing, isTrue);
    }, variant: onMac);
  });
}
