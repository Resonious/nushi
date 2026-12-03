import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _lane = 'lane (g)';

/// A state of [text] with the selection [anchor]..[head] (a caret at
/// [anchor] when [head] is null).
CodeState _state(String text, int anchor, [int? head]) => CodeState(
  doc: CodeDocument.fromRaw(text),
  selection: CodeSelection.single(SelectionRange(anchor, head ?? anchor)),
);

/// The text and caret after [tr].
(String, int) _after(Transaction? tr) {
  final s = tr!.after;
  return (s.doc.toRawString(), s.selection.primary.head);
}

void main() {
  setUp(CoreStats.reset);

  test('Backspace removes a whole cluster', skip: _lane, () {
    for (final cluster in ['👩‍💻', 'ｶﾞ', 'é', 'が']) {
      final text = 'a$cluster';
      final back = deleteBy(
        _state(text, text.length),
        Unit.grapheme,
        forward: false,
      );
      expect(_after(back), ('a', 1), reason: cluster);
      final forward = deleteBy(_state(text, 1), Unit.grapheme, forward: true);
      expect(_after(forward), ('a', 1), reason: cluster);
    }
    final selected = deleteBy(
      _state('abcd', 1, 3),
      Unit.grapheme,
      forward: false,
    );
    expect(_after(selected), ('ad', 1));
    expect(deleteBy(_state('ab', 0), Unit.grapheme, forward: false), isNull);
    final pair = deleteBy(_state('()', 1), Unit.grapheme, forward: false);
    expect(_after(pair), (')', 0), reason: 'no pair delete (C-D8)');
  });

  test('Backspace in leading spaces removes one unit', skip: _lane, () {
    final s = _state('      x', 6);
    final back = deleteBy(
      s,
      Unit.grapheme,
      forward: false,
      indent: const IndentUnit.spaces(4),
    );
    expect(_after(back), ('    x', 4));
    final odd = deleteBy(
      _state('     x', 5),
      Unit.grapheme,
      forward: false,
      indent: const IndentUnit.spaces(4),
    );
    expect(_after(odd), ('    x', 4));
    final forward = deleteBy(
      _state('    x', 0),
      Unit.grapheme,
      forward: true,
      indent: const IndentUnit.spaces(4),
    );
    expect(_after(forward), ('   x', 0), reason: 'Delete stays one unit');
  });

  test('decomposing delete', skip: _lane, () {
    for (final (text, left) in [
      ('が', 'か'),
      ('が', 'か'),
      ('é', 'e'),
      ('한', '하'),
      ('👩‍💻', ''),
    ]) {
      final tr = deleteBy(
        _state(text, text.length),
        Unit.component,
        forward: false,
      );
      expect(tr!.after.doc.text, left, reason: text);
    }
  });

  test('line ends are logical', skip: _lane, () {
    final s = _state('first line\nsecond', 3);
    expect(_after(moveBy(s, Unit.line, forward: true)).$2, 10);
    expect(_after(moveBy(s, Unit.line, forward: false)).$2, 0);
    final extended = moveBy(s, Unit.line, forward: true, extend: true)!;
    expect(extended.after.selection.primary.anchor, 3);
    expect(extended.event, EditEvent.select);
    expect(_after(moveBy(s, Unit.document, forward: true)).$2, 17);
  });

  test('Tab indents as tab_indent does', skip: _lane, () {
    const tab = IndentUnit.tabs();
    final lines = indentLines(_state('a\n\tb\nc\n', 0, 5), tab)!;
    expect(lines.after.doc.toRawString(), '\ta\n\t\tb\nc\n');
    expect(lines.after.selection.primary.head, 7);
    expect(lines.event, EditEvent.indent);
    expect(lines.scrollIntoView, isTrue);
    final caret = indentLines(_state('ab', 1), const IndentUnit.spaces(2));
    expect(_after(caret), ('a  b', 3));
    expect(caret!.event, EditEvent.type);
    final part = indentLines(_state('abcd', 1, 3), tab);
    expect(_after(part), ('a\td', 2));
    final whole = indentLines(_state('abcd\nx', 0, 4), tab);
    expect(_after(whole).$1, '\tabcd\nx');
  });

  test('Shift-Tab outdents', skip: _lane, () {
    const tab = IndentUnit.tabs();
    final back = outdentLines(_state('\ta\n\t\tb\nc\n', 0, 7), tab, tabSize: 4);
    expect(back!.after.doc.toRawString(), 'a\n\tb\nc\n');
    final four = outdentLines(_state('      x', 6), tab, tabSize: 4);
    expect(_after(four), ('  x', 2));
    for (final (size, left) in [(2, '    x'), (8, 'x')]) {
      final v = outdentLines(_state('      x', 6), tab, tabSize: size);
      expect(_after(v).$1, left, reason: '$size');
    }
    final two = outdentLines(
      _state('    x', 4),
      const IndentUnit.spaces(2),
      tabSize: 8,
    );
    expect(_after(two), ('  x', 2), reason: 'a 2-space file at tab size 8');
    expect(outdentLines(_state('x', 0), tab, tabSize: 4), isNull);
  });

  test('Return keeps the indent and splits a pair', skip: _lane, () {
    const tab = IndentUnit.tabs();
    final pair = insertNewlineAndIndent(
      CodeState(
        doc: CodeDocument.fromRaw('\t  x()'),
        selection: CodeSelection.caret(5),
      ),
      indent: tab,
    );
    // With the file's unit a tab (T5): the middle line one tab further in.
    expect(pair!.after.doc.toRawString(), '\t  x(\n\t  \t\n\t  )');
    expect(pair.after.selection.primary.head, 10);
    expect(pair.event, EditEvent.newline);
    final plain = insertNewlineAndIndent(_state('    if x {', 10), indent: tab);
    expect(_after(plain), ('    if x {\n    ', 15), reason: 'no extra (O2)');
    final cut = insertNewlineAndIndent(_state('    ab', 2), indent: tab);
    expect(_after(cut), ('  \n    ab', 5));
    final composing = CodeState(doc: CodeDocument.fromRaw('ab'))
        .update(
          changes: ChangeSet(const [Change(2, 2, 'か')], 2),
          composing: const CodeRange(2, 3),
          event: EditEvent.compose,
          addToHistory: false,
        )
        .after;
    expect(insertNewlineAndIndent(composing, indent: tab), isNull);
  });

  test('comment toggles like JetBrains', skip: _lane, () {
    const go = LanguageProfile(lineComment: '//');
    final on = toggleLineComment(_state('  a\n\n    b', 0, 10), go)!;
    expect(on.after.doc.text, '  // a\n\n  //   b');
    expect(on.event, EditEvent.comment);
    final off = toggleLineComment(on.after, go)!;
    expect(off.after.doc.text, '  a\n\n    b');
    const xml = LanguageProfile(
      blockComment: (open: '<!--', close: '-->', nests: false),
    );
    final wrapped = toggleLineComment(_state('<a/>', 0), xml)!;
    expect(wrapped.after.doc.text, '<!-- <a/> -->');
    expect(toggleLineComment(_state('x', 0), LanguageProfile.generic), isNull);
  });

  test('emacs keys as AppKit', skip: _lane, () {
    final t = transpose(_state('ab日', 2))!;
    expect(t.after.doc.text, 'a日b');
    expect(t.event, EditEvent.api);
    final kill = killToLineEnd(_state('abc\ndef', 1))!;
    expect(kill.killed, 'bc');
    expect(kill.tr.after.doc.text, 'a\ndef');
    expect(kill.tr.event, EditEvent.deleteLine);
    final atEnd = killToLineEnd(_state('abc\ndef', 3))!;
    expect(atEnd.killed, '\n');
    expect(atEnd.tr.after.doc.text, 'abcdef');
    final y = yank(_state('x', 1), 'a\r\nb')!;
    expect(y.after.doc.toRawString(), 'xa\nb');
    expect(y.event, EditEvent.paste);
    final o = openLine(_state('ab\r\ncd', 1))!;
    expect(o.after.doc.toRawString(), 'a\r\nb\r\ncd');
    expect(o.after.selection.primary.head, 1);
    expect(o.event, EditEvent.newline);
  });

  test('indent unit detection', skip: _lane, () {
    IndentUnit detect(String text) =>
        IndentUnit.detect(CodeDocument.fromRaw(text), tabSize: 4);

    expect(detect('a\n\tb\n\tc\n  d'), const IndentUnit.tabs());
    expect(detect('a\n  b\n    c\n  d'), const IndentUnit.spaces(2));
    expect(detect('a\n    b\n        c'), const IndentUnit.spaces(4));
    expect(detect('a\n   b\n      c'), const IndentUnit.spaces(3));
    expect(detect('a\nb'), const IndentUnit.spaces(4));
    expect(
      detect('a\n\tb\n  c'),
      const IndentUnit.spaces(2),
      reason: 'a tie takes spaces',
    );
  });

  test('selection commands', skip: _lane, () {
    expect(_after(selectAll(_state('ab\ncd', 1))).$2, 5);
    final word = selectWordAt(_state('foo.bar', 0), 5)!;
    expect(word.after.selection.primary.range, const CodeRange(4, 7));
    final line = selectLineAt(_state('ab\ncd\nef', 0), 1)!;
    expect(line.after.selection.primary.range, const CodeRange(3, 6));
    final typed = insertText(_state('ab', 1), 'x\ry');
    expect(typed.after.doc.toRawString(), 'ax\nyb');
    expect(typed.scrollIntoView, isTrue);
  });
}
