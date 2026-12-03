import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/editing.dart';
import '../support/widget/keys.dart';

// The clipboard edits' order (B.12.2): cut deletes before its write
// completes; paste inserts what came at the selection current then,
// unless the view went read-only, a composition started, or the
// controller was disposed meanwhile.

void main() {
  group('B-API-10', () {
    testWidgets('async order', (t) async {
      // The web reads only (decision 4).
      if (kIsWeb) return;
      final board = fakeClipboard(t);

      // cut: deleted before the clipboard write completes.
      final c = await pumpEditable(t, 'alpha beta gamma');
      c.selection = const CodeSelection.single(SelectionRange(0, 6));
      board.hold = Completer<void>();
      final cut = c.cut();
      expect(c.document.text, 'beta gamma');
      expect(board.writes, isEmpty);
      board.hold!.complete();
      board.hold = null;
      await cut;
      expect(board.writes, ['alpha ']);
      c.undo();
      expect(c.document.text, 'alpha beta gamma', reason: 'one cut step');

      // paste: at the selection current when the clipboard answers.
      board
        ..text = 'X'
        ..hold = Completer<void>();
      caretAt(c, 0);
      var paste = c.paste();
      caretAt(c, 5);
      board.hold!.complete();
      board.hold = null;
      await paste;
      expect(c.document.text, 'alphaX beta gamma');

      // After readOnly = true: nothing.
      board.hold = Completer<void>();
      paste = c.paste();
      c.readOnly = true;
      board.hold!.complete();
      board.hold = null;
      await paste;
      expect(c.document.text, 'alphaX beta gamma');
      c.readOnly = false;

      // After a composition started: nothing.
      board.hold = Completer<void>();
      paste = c.paste();
      markComposing(c, const CodeRange(0, 1));
      board.hold!.complete();
      board.hold = null;
      await paste;
      expect(c.document.text, 'alphaX beta gamma');
      c.commitComposing();

      // After dispose: nothing, and no error.
      final gone = CodeTextController('kept', readOnly: false);
      board.hold = Completer<void>();
      paste = gone.paste();
      gone.dispose();
      board.hold!.complete();
      board.hold = null;
      await expectLater(paste, completes);
    });
  });
}
