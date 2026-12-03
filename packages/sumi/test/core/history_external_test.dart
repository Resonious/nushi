import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// Twelve short lines, `line 0` to `line 11`.
String _lines() => [for (var i = 0; i < 12; i++) 'line $i'].join('\n');

void main() {
  setUp(CoreStats.reset);

  /// Records [tr] and returns the state after it.
  CodeState run(History h, Transaction tr) {
    h.record(tr);
    return tr.after;
  }

  /// Types [text] at the end of line [line].
  CodeState typeAt(History h, CodeState s, int line, String text) {
    final at = s.doc.lineEnd(line);
    return run(
      h,
      s.update(
        changes: ChangeSet([Change(at, at, text)], s.doc.length),
        selection: CodeSelection.caret(at + text.length),
        event: EditEvent.type,
      ),
    );
  }

  /// Replaces line [line]'s text from outside.
  CodeState external(History h, CodeState s, int line, String text) {
    final changes = ChangeSet([
      Change(s.doc.lineStart(line), s.doc.lineEnd(line), text),
    ], s.doc.length);
    h.external(changes, ExternalHistory.keepMapped);
    return run(
      h,
      s.update(
        changes: changes,
        event: EditEvent.external,
        addToHistory: false,
      ),
    );
  }

  // HI5.
  test('a merge keeps untouched steps and cuts at the first touched', () {
    final h = History();
    var s = CodeState(doc: CodeDocument.fromRaw(_lines()));
    s = typeAt(h, s, 1, ' typed');
    s = external(h, s, 10, 'from disk');
    final undo = h.undo(s)!;
    s = run(h, undo);
    expect(s.doc.lineText(1), 'line 1');
    expect(s.doc.lineText(10), 'from disk');

    final h2 = History();
    var s2 = CodeState(doc: CodeDocument.fromRaw(_lines()));
    s2 = typeAt(h2, s2, 10, ' typed');
    h2.breakGroup();
    s2 = external(h2, s2, 10, 'from disk');
    expect(h2.undo(s2), isNull);
    expect(h2.canUndo, isFalse);
  });

  // HI6.
  test('use theirs clears history', () {
    final h = History();
    var s = CodeState(doc: CodeDocument.fromRaw(_lines()));
    s = typeAt(h, s, 1, 'a');
    s = run(h, h.undo(s)!);
    s = typeAt(h, s, 2, 'b');
    s = run(h, h.undo(s)!);
    s = typeAt(h, s, 3, 'c');
    h.breakGroup();
    s = typeAt(h, s, 4, 'd');
    s = run(h, h.undo(s)!);
    expect(h.canUndo, isTrue);
    expect(h.canRedo, isTrue);
    h.external(
      ChangeSet(const [Change(0, 0, 'x')], s.doc.length),
      ExternalHistory.clear,
    );
    expect(h.canUndo, isFalse);
    expect(h.canRedo, isFalse);
  });

  // HI9.
  test('an endings-only change keeps history', () {
    final h = History();
    var s = CodeState(doc: CodeDocument.fromRaw(_lines()));
    s = typeAt(h, s, 3, ' typed');
    final caret = s.selection;
    final endings = ChangeSet([
      for (var l = 0; l < s.doc.lineCount - 1; l++)
        Change.ending(s.doc.lineEnd(l), LineEnding.crlf),
    ], s.doc.length);
    h.external(endings, ExternalHistory.keepMapped);
    s = run(
      h,
      s.update(
        changes: endings,
        event: EditEvent.external,
        addToHistory: false,
      ),
    );
    expect(s.selection, caret);
    expect(h.canUndo, isTrue);
    s = run(h, h.undo(s)!);
    expect(s.doc.lineText(3), 'line 3');
    expect(s.doc.lineEnding(0), LineEnding.crlf);
  });
}
