import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

void main() {
  setUp(CoreStats.reset);

  // TX8, K1's edits.
  test('a keystroke copies a path, not the document', () {
    final r = Random(8);
    var s = CodeState(doc: CodeDocument.fromRaw(codeLines(300000)));
    for (var i = 0; i < 1000; i++) {
      final line = r.nextInt(s.doc.lineCount);
      final at = s.doc.lineStart(line);
      CoreStats.reset();
      s = insertText(
        s.update(selection: CodeSelection.caret(at)).after,
        'k',
      ).after;
      expect(CoreStats.nodesCopied, lessThanOrEqualTo(128 + 4 * 32));
      expect(CoreStats.unitsCopied, lessThanOrEqualTo(s.doc.lineLength(line)));
      expect(CoreStats.unitsJoined, 0);
    }
    final long = CodeDocument.fromRaw('a\n${oneLine(2000000)}\nb');
    final mid = long.lineStart(1) + 1000000;
    CoreStats.reset();
    final typed = insertText(
      CodeState(doc: long, selection: CodeSelection.caret(mid)),
      'k',
    );
    expect(typed.after.doc.lineLength(1), 2000001);
    expect(CoreStats.unitsCopied, lessThanOrEqualTo(4096));
    expect(CoreStats.unitsJoined, 0);
  });

  // WB4.
  test('word moves in a long line stay in its chunks', () {
    final doc = CodeDocument.fromRaw(oneLine(2000000));
    var s = CodeState(doc: doc, selection: CodeSelection.caret(1000000));
    void step(Transaction? Function(CodeState) command) {
      CoreStats.reset();
      final tr = command(s);
      if (tr != null) s = tr.after;
      expect(CoreStats.unitsJoined, 0);
      // A.14 names no counter for WB4's units read; the commands count
      // the piece of the line they read in unitsScanned.
      expect(CoreStats.unitsScanned, greaterThan(0));
      expect(CoreStats.unitsScanned, lessThanOrEqualTo(3 * 4096));
    }

    for (var i = 0; i < 100; i++) {
      step((s) => moveBy(s, Unit.word, forward: true));
      step((s) => moveBy(s, Unit.word, forward: false));
      step((s) => deleteBy(s, Unit.word, forward: false));
      step((s) => selectWordAt(s, s.selection.primary.head));
    }
  });
}
