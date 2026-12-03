import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget/deltas.dart';
import '../support/widget/editing.dart';
import '../support/widget/keys.dart';

// Return (B.9.1): a "\n" in a delta, AppKit's insertNewline: selector,
// and performAction(newline) all meet the one newline command with
// indent; none doubles another. Enter as a selector (B-IME-13) is the
// routing's, in keys_mac_editable_test.

const _source = 'fn main() {\n    let x = 1;\n}';

void main() {
  group('B-IME-6', () {
    // A delta inserting "\n" runs the newline command once, keeping the
    // line's indent; performAction(newline) alone inserts nothing.
    testWidgets('newline from the delta', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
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
  });

  group('B.9.1, carriage returns', () {
    // A CRLF or a lone CR in a delta (an input method or dictation on
    // Windows) is a line break: each runs the newline command with the
    // split line's own ending, never a CR kept in the text.
    testWidgets('CR and CRLF in a delta are breaks', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(t, 'ab\ncd', caret: 2);
      await typeText(t, 'x\r\ny');
      expect(c.document.toRawString(), 'abx\ny\ncd');
      await typeText(t, 'p\rq');
      expect(c.document.toRawString(), 'abx\nyp\nq\ncd');
      expect(c.document.lineText(1), 'yp');
      final crlf = await pumpEditable(t, 'ab\r\ncd', caret: 2);
      await typeText(t, 'x\ry');
      expect(crlf.document.toRawString(), 'abx\r\ny\r\ncd');
    }, variant: macAndLinux);
  });

  group('B-IME-12', () {
    // A dead key's accent marked, then a delta inserting "\n" that ends
    // the composition: the accent is kept and one break with indent
    // follows (the commit recorded first, so the newline is not refused).
    testWidgets('newline that ends a composition', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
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
  });
}
