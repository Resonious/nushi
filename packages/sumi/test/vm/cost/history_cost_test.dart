import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _lane = 'lane (b)';

/// [count] one-character insertions, each its own group (the caret moves
/// between them), at the end of line [line] of [state].
CodeState _edits(History h, CodeState state, int count, {int line = 0}) {
  var s = state;
  for (var i = 0; i < count; i++) {
    final at = s.doc.lineEnd(line);
    final tr = s.update(
      changes: ChangeSet([Change(at, at, 'x')], s.doc.length),
      selection: CodeSelection.caret(at + 1),
      event: EditEvent.type,
    );
    h
      ..record(tr)
      ..breakGroup();
    s = tr.after;
  }
  return s;
}

void main() {
  setUp(CoreStats.reset);

  // HI7.
  test('history is capped by bytes kept', skip: _lane, () {
    final doc = CodeDocument.fromRaw(codeLines(300000));
    final h = History();
    _edits(h, CodeState(doc: doc), 10000);
    expect(h.bytes, lessThanOrEqualTo(10000 * 66));
    expect(CoreStats.historyBytes, h.bytes);

    final small = History(capBytes: 4096);
    var s = CodeState(doc: doc);
    for (var i = 0; i < 200; i++) {
      s = _edits(small, s, 1);
      expect(small.bytes, lessThanOrEqualTo(4096));
    }

    final few = History(maxGroups: 1000);
    s = _edits(few, CodeState(doc: doc), 1500);
    var groups = 0;
    for (var tr = few.undo(s); tr != null; tr = few.undo(s)) {
      s = tr.after;
      groups++;
    }
    expect(groups, 1000);
  });

  // HI8, K29.
  test('a merge rebases each entry once', skip: _lane, () {
    final h = History();
    var s = CodeState(doc: CodeDocument.fromRaw(codeLines(20000)));
    s = _edits(h, s, 10000);
    CoreStats.reset();
    final at = s.doc.lineStart(19000);
    h.external(
      ChangeSet([Change(at, at, 'from disk\n')], s.doc.length),
      ExternalHistory.keepMapped,
    );
    expect(CoreStats.historyRebases, lessThanOrEqualTo(10000));
    expect(h.canUndo, isTrue);
  });
}
