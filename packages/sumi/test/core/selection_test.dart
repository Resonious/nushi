import 'dart:math';

import 'package:characters/characters.dart';
import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// Research-unicode-cjk F1's samples plus Hangul jamo, Thai, Devanagari.
const _samples = [
  'é', '👩‍💻', '👨‍👩‍👧', '🇯🇵', '❤️', 'が', 'ｶﾞ', //
  '각', 'กำ', 'नमस्ते', '👍🏽', '\r\n',
];

Set<int> _edges(String text) {
  final out = <int>{0};
  var at = 0;
  for (final c in text.characters) {
    at += c.length;
    out.add(at);
  }
  return out;
}

void main() {
  setUp(CoreStats.reset);

  // SE1.
  test('selection ends sit on cluster boundaries', () {
    for (final s in _samples) {
      final line = 'a${s}b$s';
      final doc = CodeDocument.fromRaw('$line\n$line');
      final edges = _edges(line);
      for (var a = 0; a <= doc.length; a++) {
        for (final h in [a, doc.length - a]) {
          final sel = CodeSelection.single(SelectionRange(a, h)).snapped(doc);
          for (final end in [sel.primary.anchor, sel.primary.head]) {
            final pos = doc.posAt(end);
            expect(edges, contains(pos.column), reason: '$s at $a');
          }
        }
      }
    }
  });

  // SE2.
  test('v1 holds one range', () {
    expect(
      () => CodeSelection(const [
        SelectionRange.caret(0),
        SelectionRange.caret(1),
      ]),
      throwsArgumentError,
    );
    expect(
      () => CodeSelection(const [SelectionRange.caret(0)], main: 1),
      throwsArgumentError,
    );
  });

  // SE3.
  test('external insert at the caret puts it after', () {
    final doc = CodeDocument.fromRaw('abc');
    final insert = ChangeSet(const [Change(1, 1, 'XY')], doc.length);
    expect(CodeSelection.caret(1).map(insert, external: true).primary.head, 3);
    expect(CodeSelection.caret(1).map(insert, external: false).primary.head, 1);
    const range = CodeSelection.single(SelectionRange(1, 2));
    final mapped = range.map(insert, external: false).primary;
    expect((mapped.anchor, mapped.head), (3, 4));
    final ending = ChangeSet([
      Change.ending(doc.length, LineEnding.crlf),
    ], doc.length);
    expect(
      CodeSelection.caret(2).map(ending, external: true),
      CodeSelection.caret(2),
    );
  });

  // SE4: the line-and-column rule, applied by CodeState.update for an
  // external transaction.
  test('a replaced caret keeps its line and column', () {
    final doc = CodeDocument.fromRaw(codeLines(20000));
    final caret = doc.offsetAt(const CodePos(12000, 7));
    final state = CodeState(doc: doc, selection: CodeSelection.caret(caret));
    final from = doc.lineStart(11000);
    final to = doc.lineStart(13001);
    final insert = [for (var i = 0; i < 2001; i++) 'new line $i\n'].join();
    final tr = state.update(
      changes: ChangeSet([Change(from, to, insert)], doc.length),
      event: EditEvent.external,
      addToHistory: false,
    );
    final after = tr.after;
    final pos = after.doc.posAt(after.selection.primary.head);
    expect(pos.line, 12000);
    expect(pos.column, min(7, after.doc.lineLength(12000)));
  });

  // SE5.
  test('bias kept by moves, reset by edits', () {
    final state = CodeState(doc: CodeDocument.fromRaw('abc def'));
    final moved = state
        .update(
          selection: const CodeSelection.single(
            SelectionRange.caret(4, bias: CaretBias.upstream),
          ),
          event: EditEvent.select,
        )
        .after;
    expect(moved.selection.primary.bias, CaretBias.upstream);
    final edited = moved
        .update(changes: ChangeSet(const [Change(0, 0, 'x')], moved.doc.length))
        .after;
    expect(edited.selection.primary.bias, CaretBias.downstream);
  });
}
