import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget/deltas.dart';
import '../support/widget/editing.dart';
import '../support/widget/keys.dart';

// Return (B.9.1): a "\n" in a delta, AppKit's insertNewline: selector,
// and performAction(newline) all meet the one newline command with
// indent; none doubles another.

const _source = 'fn main() {\n    let x = 1;\n}';

void main() {
  group('B-IME-6', () {
    // A delta inserting "\n" runs the newline command once, keeping the
    // line's indent; performAction(newline) alone inserts nothing.
    testWidgets('newline from the delta', (t) async {
      final c = await pumpEditable(t, _source);
      final d = c.document;
      caretAt(c, d.lineEnd(1));
      await t.pump();
      await enter(t);
      expect(c.document.text, 'fn main() {\n    let x = 1;\n    \n}');
      expect(caretOf(c), c.document.lineEnd(2));
      final text = c.document.text;
      await t.testTextInput.receiveAction(TextInputAction.newline);
      await t.pump();
      expect(c.document.text, text);
    }, variant: macAndLinux);
  }, skip: 'lane (a)');

  group('B-IME-12', () {
    // A dead key's accent marked, then a delta inserting "\n" that ends
    // the composition: the accent is kept and one break with indent
    // follows (the commit recorded first, so the newline is not refused).
    testWidgets('newline that ends a composition', (t) async {
      final c = await pumpEditable(t, '    word', caret: 8);
      await compose(t, '´');
      final w = lastSent(t);
      await sendDeltas(t, [
        const TextEditingDeltaInsertion(
          oldText: '    word´',
          textInserted: '\n',
          insertionOffset: 9,
          selection: TextSelection.collapsed(offset: 10),
          composing: TextRange.empty,
        ),
      ]);
      expect(w.text, isNotEmpty);
      expect(c.document.text, '    word´\n    ');
      expect(c.isComposing, isFalse);
      expect(caretOf(c), c.document.length);
    }, variant: macAndLinux);
  }, skip: 'lane (a)');

  group('B-IME-13', () {
    // Enter through the test key handler arrives as insertNewline: on
    // macOS; it gives the same text as a "\n" delta.
    testWidgets('enter as a selector', (t) async {
      final byDelta = await pumpEditable(t, _source);
      caretAt(byDelta, byDelta.document.lineEnd(1));
      await t.pump();
      await enter(t);
      final expected = byDelta.document.text;

      final byKey = await pumpEditable(t, _source);
      caretAt(byKey, byKey.document.lineEnd(1));
      await t.pump();
      await press(t, LogicalKeyboardKey.enter);
      expect(byKey.document.text, expected);

      final bySelector = await pumpEditable(t, _source);
      caretAt(bySelector, bySelector.document.lineEnd(1));
      await t.pump();
      await selectors(t, ['insertNewline:']);
      expect(bySelector.document.text, expected);
    }, variant: onMac);
  }, skip: 'lane (b)');
}
