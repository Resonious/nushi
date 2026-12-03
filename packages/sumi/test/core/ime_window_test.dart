import 'package:characters/characters.dart';
import 'package:sumi/core.dart';
import 'package:sumi/src/state/ime_window.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

void main() {
  setUp(CoreStats.reset);

  // SE6. S4's lane (a) builds imeWindow (the S0 rows are record-only,
  // ruling 2026-12-03).
  test('the window rule', skip: 'lane (a)', () {
    final doc = CodeDocument.fromRaw('first line\nsecond line\nthird\nfourth');
    final three = CodeSelection.single(SelectionRange(2, doc.lineStart(2) + 3));
    final w = imeWindow(doc, three, null);
    expect(w.start, 0);
    expect(w.text, 'first line\nsecond line\nthird');
    expect((w.selectionStart, w.selectionEnd), (2, doc.lineStart(2) + 3));
    expect((w.composingStart, w.composingEnd), (-1, -1));

    final caretLine = imeWindow(doc, CodeSelection.caret(13), null);
    expect(caretLine.text, 'second line');
    expect(caretLine.start, 11);
    expect(caretLine.selectionStart, 2);

    final b = StringBuffer();
    while (b.length < 2000000) {
      b.write('ab漢字👩‍💻é ');
    }
    final long = CodeDocument.fromRaw(b.toString());
    const caret = 1000003;
    final slice = imeWindow(long, CodeSelection.caret(caret), null);
    expect(slice.text.length, lessThanOrEqualTo(4096));
    expect(slice.start, lessThan(caret));
    expect(caret - slice.start, closeTo(2048, 8));
    final edges = <int>{0};
    var at = 0;
    for (final c in long.lineText(0).characters) {
      at += c.length;
      edges.add(at);
    }
    expect(edges, contains(slice.start));
    expect(edges, contains(slice.start + slice.text.length));
    expect(slice.selectionStart, caret - slice.start);

    final wide = imeWindow(
      long,
      const CodeSelection.single(SelectionRange(10, caret)),
      null,
    );
    expect(wide.text.length, lessThanOrEqualTo(4096));
    expect(wide.selectionEnd, caret - wide.start);
    expect(wide.selectionStart, 0);

    final composing = imeWindow(
      long,
      CodeSelection.caret(caret),
      const CodeRange(caret - 2, caret),
    );
    expect(composing.composingStart, caret - 2 - composing.start);
    expect(composing.composingEnd, caret - composing.start);
  });
}
