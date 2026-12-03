import 'dart:math';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _lane = 'lane (g)';
const _tab = IndentUnit.tabs();

CodeState _at(String raw, int caret) => CodeState(
  doc: CodeDocument.fromRaw(raw),
  selection: CodeSelection.caret(caret),
);

void main() {
  setUp(CoreStats.reset);

  // LE1.
  test(
    "editing one line of a mixed file keeps every other line's ending",
    skip: _lane,
    () {
      final raw = mixedEndings(50, seed: 3);
      final doc = CodeDocument.fromRaw(raw);
      final at = doc.lineEnd(20);
      final after = ChangeSet([
        Change(at, at, ' edited'),
      ], doc.length).apply(doc).toRawString();
      final cut = doc.rawLines(0, 20).join().length + doc.lineLength(20);
      expect(after, '${raw.substring(0, cut)} edited${raw.substring(cut)}');
    },
  );

  // LE2.
  test("Return copies the split line's ending", skip: _lane, () {
    final s = _at('a\nb\r\nc\nd\n', 3);
    final tr = insertNewlineAndIndent(s, indent: _tab)!;
    expect(tr.after.doc.toRawString(), 'a\nb\r\n\r\nc\nd\n');
  });

  // LE3.
  test('pasted breaks take the dominant ending', skip: _lane, () {
    final s = _at('x\ny\nz', 1);
    final tr = insertText(s, 'a\r\nb\rc\nd', event: EditEvent.paste);
    expect(tr.after.doc.toRawString(), 'xa\nb\nc\nd\ny\nz');
  });

  // LE5.
  test('Return on the last line takes the dominant ending', skip: _lane, () {
    final end = insertNewlineAndIndent(_at('a\r\nb', 3), indent: _tab)!;
    expect(end.after.doc.toRawString(), 'a\r\nb\r\n');
    expect(end.after.doc.lineEnding(2), LineEnding.none);
    final empty = insertNewlineAndIndent(_at('a\r\n', 2), indent: _tab)!;
    expect(empty.after.doc.toRawString(), 'a\r\n\r\n');
    final pair = insertNewlineAndIndent(_at('a\r\n{}', 3), indent: _tab)!;
    expect(pair.after.doc.toRawString(), 'a\r\n{\r\n\t\r\n}');
    final open = openLine(_at('a\r\nbc', 3))!;
    expect(open.after.doc.toRawString(), 'a\r\nb\r\nc');
  });

  // LE6 (also a fuzz invariant).
  test('none only at the end', skip: _lane, () {
    final r = Random(6);
    var s = _at(mixedEndings(20, seed: 6), 0);
    for (var i = 0; i < 2000; i++) {
      final text = s.doc.text;
      final caret = resolveOffset(text, r.nextInt(1 << 20));
      s = s.update(selection: CodeSelection.caret(caret)).after;
      final tr = switch (r.nextInt(6)) {
        0 => insertNewlineAndIndent(s, indent: _tab),
        1 => openLine(s),
        2 => insertText(s, ['a', '\r\n', '\n', '\r', 'b\nc'][r.nextInt(5)]),
        3 => deleteBy(s, Unit.grapheme, forward: r.nextBool()),
        4 => killToLineEnd(s)?.tr,
        _ => indentLines(s, _tab),
      };
      if (tr != null) s = tr.after;
      final doc = s.doc;
      for (var l = 0; l < doc.lineCount - 1; l++) {
        expect(doc.lineEnding(l), isNot(LineEnding.none), reason: 'op $i');
      }
      expect(doc.lineEnding(doc.lineCount - 1), LineEnding.none);
    }
  });
}
