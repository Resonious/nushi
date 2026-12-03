import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/editing.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-API-2', () {
    // readOnly flipped live keeps text, history, selection, folds and
    // scroll (R7); the input connection closes, then opens again.
    testWidgets('live flip', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final source = [
        'fn outer() {',
        for (var i = 0; i < 200; i++) '    line $i',
        '}',
        'fn tail() {}',
      ].join('\n');
      final c = await pumpEditable(t, source, caret: 3);
      await typeText(t, 'X');
      await settleWork(t);
      c.fold(0);
      await t.pump();
      c.selection = CodeSelection.single(
        SelectionRange(c.document.lineStart(0), c.document.lineStart(0) + 2),
      );
      await t.pump();
      final doc = c.document;
      final selection = c.selection;
      final folds = c.keptFolds;
      final pixels = verticalOf(t).pixels;
      expect(t.testTextInput.hasAnyClients, isTrue);

      c.readOnly = true;
      await t.pump();
      expect(t.testTextInput.hasAnyClients, isFalse);
      expect(c.document, same(doc));
      expect(c.selection, selection);
      expect(c.keptFolds, folds);
      expect(c.canUndo, isTrue);
      expect(verticalOf(t).pixels, pixels);

      c.readOnly = false;
      await t.pump();
      expect(t.testTextInput.hasAnyClients, isTrue);
      expect(lastSent(t).text, doc.lineText(0));
      c.undo();
      expect(c.document.lineText(0), 'fn outer() {');
      expect(caretLine(c), 0);
    }, variant: macAndLinux);
  });
}
