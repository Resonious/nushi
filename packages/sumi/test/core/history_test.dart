import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// A history and a state the test edits through transactions, as
/// CodeModel.dispatch does.
final class _Editor {
  new(String raw) : state = CodeState(doc: CodeDocument.fromRaw(raw));

  final History history = History();
  CodeState state;

  void _apply(Transaction tr) {
    history.record(tr);
    state = tr.after;
  }

  /// Replaces from..to with [insert] and puts the caret at [caret].
  void edit(int from, int to, String insert, EditEvent event, int caret) =>
      _apply(
        state.update(
          changes: ChangeSet([Change(from, to, insert)], state.doc.length),
          selection: CodeSelection.caret(caret),
          event: event,
        ),
      );

  void type(String s) {
    final at = state.selection.primary.head;
    edit(
      at,
      at,
      s,
      s == '\n' ? EditEvent.newline : EditEvent.type,
      at + s.length,
    );
  }

  void backspace() {
    final at = state.selection.primary.head;
    edit(at - 1, at, '', EditEvent.deleteBack, at - 1);
  }

  void select(int caret) => _apply(
    state.update(
      selection: CodeSelection.caret(caret),
      event: EditEvent.select,
    ),
  );

  int undoAll() {
    var steps = 0;
    for (var tr = history.undo(state); tr != null; tr = history.undo(state)) {
      _apply(tr);
      steps++;
    }
    return steps;
  }
}

void main() {
  setUp(CoreStats.reset);

  // HI2.
  test('typing groups as a Mac field does', () {
    final e = _Editor('');
    ['a', 'b', 'c'].forEach(e.type);
    e
      ..backspace()
      ..type('\n')
      ..type('d');
    expect(e.state.doc.text, 'ab\nd');
    expect(e.undoAll(), 1);
    expect(e.state.doc.text, '');

    final moved = _Editor('xyz')
      ..select(0)
      ..type('a')
      ..select(4)
      ..type('b');
    expect(moved.undoAll(), 2);

    final idle = _Editor('xyz')
      ..select(0)
      ..type('a');
    idle._apply(idle.state.update(event: EditEvent.select));
    idle.type('b');
    expect(idle.undoAll(), 1);

    final pasted = _Editor('')
      ..type('a')
      ..edit(1, 1, 'pasted', EditEvent.paste, 7)
      ..type('b');
    expect(pasted.undoAll(), 3);

    final saved = _Editor('')..type('a');
    saved.history.breakGroup();
    saved.type('b');
    expect(saved.undoAll(), 2);
  });

  // HI3.
  test('a composition records once, at commit', () {
    final e = _Editor('')..type('x');
    var s = e.state;
    for (final marked in ['に', 'にほ']) {
      final tr = s.update(
        changes: ChangeSet([
          Change(1, s.composing?.end ?? 1, marked),
        ], s.doc.length),
        composing: CodeRange(1, 1 + marked.length),
        selection: CodeSelection.caret(1 + marked.length),
        event: EditEvent.compose,
        addToHistory: false,
      );
      e.history.record(tr);
      s = tr.after;
    }
    final commit = s.update(
      changes: ChangeSet([Change(1, s.composing!.end, '日本')], s.doc.length),
      clearComposing: true,
      selection: CodeSelection.caret(3),
      event: EditEvent.compose,
    );
    e._apply(commit);
    expect(e.state.doc.text, 'x日本');
    expect(e.undoAll(), 1);
    expect(e.state.doc.text, '');

    // With an undo entry and a redo entry first, so a cancel that touched
    // history shows.
    final cancelled = _Editor('ab')
      ..select(2)
      ..type('c')
      ..select(0)
      ..select(3)
      ..type('d');
    final undone = cancelled.history.undo(cancelled.state)!;
    cancelled._apply(undone);
    expect(cancelled.history.canUndo, isTrue);
    expect(cancelled.history.canRedo, isTrue);
    // The composition replaces the selected `c`; the cancel puts it back,
    // so its net change is not empty but the text is as it started.
    final mark = cancelled.state.update(
      changes: ChangeSet(const [Change(2, 3, 'か')], 3),
      composing: const CodeRange(2, 3),
      event: EditEvent.compose,
      addToHistory: false,
    );
    cancelled.history.record(mark);
    final cancel = mark.after.update(
      changes: ChangeSet(const [Change(2, 3, 'c')], 3),
      clearComposing: true,
      event: EditEvent.compose,
      addToHistory: false,
    );
    cancelled
      ..state = cancel.after
      ..history.record(cancel);
    expect(cancelled.history.canUndo, isTrue);
    expect(cancelled.history.canRedo, isTrue);
    cancelled._apply(cancelled.history.undo(cancelled.state)!);
    expect(cancelled.state.doc.text, 'ab');
  });

  // HI4.
  test('block commands are one step', () {
    for (final event in [
      EditEvent.indent,
      EditEvent.outdent,
      EditEvent.comment,
    ]) {
      final e = _Editor('a\nb\nc');
      e._apply(
        e.state.update(
          changes: ChangeSet(const [
            Change(0, 0, '  '),
            Change(2, 2, '  '),
            Change(4, 4, '  '),
          ], 5),
          event: event,
        ),
      );
      expect(e.undoAll(), 1, reason: event.name);
      expect(e.state.doc.text, 'a\nb\nc');
    }
  });

  // A.13.1: undo and redo are commands, so the view reveals their caret.
  test('undo and redo reveal the caret', () {
    final e = _Editor('ab')..type('x');
    final undo = e.history.undo(e.state)!;
    expect(undo.scrollIntoView, isTrue);
    e._apply(undo);
    expect(e.history.redo(e.state)!.scrollIntoView, isTrue);
  });
}
