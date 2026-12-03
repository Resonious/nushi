import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/deltas.dart';
import '../support/widget/editing.dart';
import '../support/widget/keys.dart';

// The window the input client sends (B.9.1, A.4): bounded, re-sent after
// a stale delta, the whole of a short multi-line selection, and a delta
// over a clipped selection acting on the clipped part only.

void main() {
  group('B-IME-2', () {
    // Every setEditingState carries at most 4,096 units: on a 5 MB file,
    // on a 2 MB single line, and while typing, composing and moving in a
    // 1 MiB file (K14).
    testWidgets('bounded', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final big = await pumpEditable(t, japanese(5 << 20), caret: 1 << 20);
      await typeText(t, 'x');
      caretAt(big, big.document.length ~/ 2);
      await t.pump();
      expect(CodeTextStats.platformTextSent, inInclusiveRange(1, 4096));

      CodeTextStats.reset();
      await pumpEditable(t, oneLine(2000000), caret: 1000000, wrap: false);
      await typeText(t, 'y');
      expect(lastSent(t).text.length, lessThanOrEqualTo(4096));
      expect(CodeTextStats.platformTextSent, inInclusiveRange(1, 4096));

      CodeTextStats.reset();
      final mid = await pumpEditable(t, codeLines(62000), caret: 1 << 19);
      final from = t.testTextInput.log.length;
      await typeEach(t, 'abc');
      await compose(t, 'に');
      await commit(t, '日');
      await press(t, LogicalKeyboardKey.arrowDown);
      caretAt(mid, mid.document.lineStart(15000));
      await t.pump();
      final sent = sentStates(t, from: from);
      expect(sent, isNotEmpty);
      for (final v in sent) {
        expect(v.text.length, lessThanOrEqualTo(4096));
      }
      expect(CodeTextStats.platformTextSent, lessThanOrEqualTo(4096));
    }, variant: macAndLinux);
  });

  group('B.9.1, no echo', () {
    // A typed delta is never echoed: the engine already holds what it
    // sent, so the client sends no window after a character or an input
    // method's Backspace (a deletion delta).
    testWidgets('typing sends nothing back', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      await pumpEditable(t, 'one\ntwo\nthree', caret: 7);
      for (final ch in ['a', 'b', 'c']) {
        final before = t.testTextInput.log.length;
        await typeText(t, ch);
        expect(sentStates(t, from: before), isEmpty, reason: ch);
      }
      final v = agreedValue(t);
      final at = v.selection.start;
      final before = t.testTextInput.log.length;
      await sendDeltas(t, [
        TextEditingDeltaDeletion(
          oldText: v.text,
          deletedRange: TextRange(start: at - 1, end: at),
          selection: TextSelection.collapsed(offset: at - 1),
          composing: TextRange.empty,
        ),
      ]);
      expect(sentStates(t, from: before), isEmpty, reason: 'Backspace');
    }, variant: macAndLinux);
  });

  group('B-IME-9', () {
    // An insertion whose oldText is not the agreed window lands at the
    // selection; the client counts one resync and sends the window again.
    testWidgets('resync', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'one\ntwo\nthree', caret: 5);
      final from = t.testTextInput.log.length;
      await sendDeltas(t, [
        const TextEditingDeltaInsertion(
          oldText: 'stale window',
          textInserted: 'Z',
          insertionOffset: 0,
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange.empty,
        ),
      ]);
      expect(c.document.text, 'one\ntZwo\nthree');
      expect(caretOf(c), 6);
      expect(CodeTextStats.imeResyncs, 1);
      final resent = sentStates(t, from: from);
      expect(resent, hasLength(1));
      expect(resent.single.text, 'tZwo');
      expect(resent.single.selection, const TextSelection.collapsed(offset: 2));

      // A stale deletion is dropped, and resyncs again.
      await sendDeltas(t, [
        const TextEditingDeltaDeletion(
          oldText: 'something else',
          deletedRange: TextRange(start: 0, end: 2),
          selection: TextSelection.collapsed(offset: 0),
          composing: TextRange.empty,
        ),
      ]);
      expect(c.document.text, 'one\ntZwo\nthree');
      expect(CodeTextStats.imeResyncs, 2);
    }, variant: macAndLinux);
  });

  group('B-IME-10', () {
    // A selection over three short lines is the window whole, and a
    // replacement over it (reconversion) replaces exactly it.
    testWidgets('a three-line selection is the window', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'zero\nalpha\nbeta\ngamma\ndelta');
      final d = c.document;
      final start = d.lineStart(1) + 1;
      final end = d.lineStart(3) + 2;
      c.selection = CodeSelection.single(SelectionRange(start, end));
      await t.pump();
      final w = lastSent(t);
      expect(w.text, 'alpha\nbeta\ngamma');
      expect(w.selection, const TextSelection(baseOffset: 1, extentOffset: 13));
      await sendDeltas(t, [
        TextEditingDeltaReplacement(
          oldText: w.text,
          replacementText: '日本',
          replacedRange: const TextRange(start: 1, end: 13),
          selection: const TextSelection.collapsed(offset: 3),
          composing: TextRange.empty,
        ),
      ]);
      expect(c.document.text, 'zero\na日本mma\ndelta');
      expect(caretOf(c), start + 2);
    }, variant: macAndLinux);

    // Over a selection longer than the window, a reconversion (a
    // replacement that opens a composition) acts on the part the window
    // holds: nothing the input method did not see changes.
    testWidgets('clipped selection', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final lines = [for (var i = 0; i < 400; i++) 'line $i of the long run'];
      final c = await pumpEditable(t, lines.join('\n'));
      final d = c.document;
      final start = d.lineStart(10) + 2;
      final end = d.lineStart(390) + 5;
      c.selection = CodeSelection.single(SelectionRange(start, end));
      await t.pump();
      final w = lastSent(t);
      expect(w.text.length, lessThanOrEqualTo(4096));
      final s = w.selection;
      // The lines selected pass 4,096 units, so the window is the head's
      // line and the selection is clipped to its first five units.
      expect(w.text, lines[390]);
      expect(s, const TextSelection(baseOffset: 0, extentOffset: 5));
      await sendDeltas(t, [
        TextEditingDeltaReplacement(
          oldText: w.text,
          replacementText: 'R',
          replacedRange: TextRange(start: s.start, end: s.end),
          selection: TextSelection.collapsed(offset: s.start + 1),
          composing: TextRange(start: s.start, end: s.start + 1),
        ),
      ]);
      expect(c.isComposing, isTrue);
      final after = c.document;
      // Every line the window did not show is as it was.
      for (var i = 0; i < 390; i++) {
        expect(after.lineText(i), lines[i], reason: 'line $i');
      }
      expect(after.lineText(390), 'R${lines[390].substring(5)}');
      expect(after.lineCount, lines.length);
    }, variant: macAndLinux);

    // Typing over a selection wider than the window (select all in a big
    // file, then a key) replaces the whole selection, as a text field
    // does: the engine's replacement of its clipped selection that opens
    // no composition is typing, not a reconversion.
    testWidgets('select all, then type', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final line = 'abcdefghij' * 300;
      final c = await pumpEditable(t, [line, line, line].join('\n'));
      c.selectAll();
      await t.pump();
      expect(lastSent(t).text.length, lessThanOrEqualTo(4096));
      await typeText(t, 'x');
      expect(c.document.text, 'x');
      expect(caretOf(c), 1);
      c.undo();
      expect(c.document.lineCount, 3);
      expect(c.document.lineText(0), line);
    }, variant: macAndLinux);
  });
}
