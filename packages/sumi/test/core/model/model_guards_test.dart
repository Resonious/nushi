import 'dart:async';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// Twelve short lines, `line 0` to `line 11`, ending in [ending].
String _lines(String ending) =>
    [for (var i = 0; i < 12; i++) 'line $i'].join(ending);

void main() {
  late SyncExecutor executor;
  setUp(() {
    CoreStats.reset();
    executor = SyncExecutor();
    debugDefaultExecutor = executor;
  });

  CodeModel open(String raw, {CodeModelOptions? options}) {
    final m = CodeModel(raw, options: options ?? const CodeModelOptions());
    addTearDown(m.dispose);
    return m;
  }

  // A.5, A-D22: a line from disk whose text is unchanged and only its
  // terminator differs is an ending-only change.
  test('an external line edit that only changes a terminator', () {
    final m = open(_lines('\n'))
      ..run((s) => s.update(selection: CodeSelection.caret(s.doc.lineEnd(5))))
      ..run((s) => insertText(s, 'X'));
    m
      ..markSaved(m.doc)
      ..applyExternal([
        (fromLine: 5, toLine: 6, rawLines: ['line 5X\r\n']),
      ]);
    expect(m.canUndo, isTrue);
    expect(m.doc.lineEnding(5), LineEnding.crlf);
    expect(m.doc.lineText(5), 'line 5X');
    final version = m.version;
    m.applyExternal([
      (fromLine: 2, toLine: 4, rawLines: ['line 2\n', 'line 3\n']),
    ]);
    expect(m.version, version);
    m.applyExternal([
      (fromLine: 2, toLine: 4, rawLines: ['line 2\n', 'line three\r\n']),
    ]);
    expect(m.doc.lineText(3), 'line three');
    expect(m.doc.lineEnding(3), LineEnding.crlf);
    expect(m.doc.lineEnding(2), LineEnding.lf);
    expect(m.canUndo, isTrue);
  });

  // A.3.1, A.13: the current version maps through no change.
  test('changes since the current version are empty', () {
    final m = open('abc');
    expect(m.changesSince(m.version)?.isEmpty, isTrue);
    expect(m.changesSince(m.version)?.lengthBefore, 3);
  });

  // A.7.3: only applyExternal, replaceAll, undo and redo make these.
  test('dispatch refuses document changes tagged external, undo or redo', () {
    final m = open('abc def')..run((s) => insertText(s, 'ab'));
    for (final event in [EditEvent.external, EditEvent.undo, EditEvent.redo]) {
      final tr = m.state.update(
        changes: ChangeSet(const [Change(6, 6, 'z')], m.doc.length),
        event: event,
      );
      expect(() => m.dispatch(tr), throwsArgumentError);
    }
    expect(m.doc.text, 'abc def'.replaceRange(0, 0, 'ab'));
    expect(m.undo(), isTrue);
    expect(m.doc.text, 'abc def');
  });

  // A.11.2: a throwing job's error reaches the zone, not nowhere.
  test('a worker error reaches the zone', () {
    final errors = <Object>[];
    runZonedGuarded(() {
      open(
        'func f() {}',
        options: CodeModelOptions(
          language: 'go',
          syntax: (_) => throw StateError('no engine'),
        ),
      ).hint(0, 0);
      executor.flush();
    }, (e, _) => errors.add(e));
    expect(errors, isNotEmpty);
  });

  // A.3.1: a state's selection and composing range lie in its document.
  test('a selection outside the document is refused', () {
    final m = open('hello');
    for (final at in [999, -3]) {
      expect(
        () => m.state.update(selection: CodeSelection.caret(at)),
        throwsRangeError,
      );
    }
    expect(
      () => m.state.update(composing: const CodeRange(2, 9)),
      throwsRangeError,
    );
    expect(
      () => CodeState(
        doc: CodeDocument.fromRaw('ab'),
        selection: CodeSelection.caret(3),
      ),
      throwsRangeError,
    );
    expect(m.run((s) => s.update(selection: CodeSelection.caret(5))), isTrue);
  });

  test('a tab size below 1 is refused before anything changes', () {
    expect(
      () => CodeModel('a', options: const CodeModelOptions(tabSize: 0)),
      throwsRangeError,
    );
    final m = open('a\tb');
    expect(() => m.tabSize = -1, throwsRangeError);
    expect(m.tabSize, 4);
    m.tabSize = 2;
    expect(m.tabSize, 2);
  });

  test('the model keeps its word breaker', () {
    const words = _NoWords();
    final m = open('a', options: const CodeModelOptions(words: words));
    expect(m.words, same(words));
  });
}

/// A breaker with no words.
final class _NoWords implements WordBreaker {
  const new();

  @override
  CodeRange wordAt(String text, int column) => CodeRange.collapsed(column);

  @override
  int? nextStop(String text, int column) => null;

  @override
  int? previousStop(String text, int column) => null;
}
