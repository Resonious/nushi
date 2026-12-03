import 'dart:async';

import 'package:sumi/core.dart';
import 'package:sumi/src/work/messages.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// `func fN() {` blocks of two body lines and a closer.
String _blocks(int n) =>
    [for (var i = 0; i < n; i++) 'func f$i() {\n\tbody $i a\n\tbody $i b\n}']
        .join('\n');

/// A host source answering later, by hand.
final class _LateSource implements FoldSource {
  final calls = <(int, Completer<List<FoldRange>>)>[];

  @override
  Future<List<FoldRange>> rangesFor(CodeDocument doc, int version) {
    final c = Completer<List<FoldRange>>();
    calls.add((version, c));
    return c.future;
  }
}

/// A stand-in highlighter: every line one span of style 1.
final class _OneSpan implements SyntaxEngine {
  @override
  LineTokenizer? get lineTokenizer => null;

  @override
  int? get wholePassLimit => null;

  @override
  List<LineSpans?> highlightLines(List<String> lines) => [
    for (final l in lines) LineSpans.fromList([0, l.length, 1]),
  ];
}

SyntaxEngine _oneSpan(String language) => _OneSpan();

void main() {
  late SyncExecutor executor;
  setUp(() {
    CoreStats.reset();
    executor = SyncExecutor();
    debugDefaultExecutor = executor;
  });

  CodeModel open(String raw, {CodeModelOptions? options, CodePos? caret}) {
    final m = CodeModel(
      raw,
      options: options ?? const CodeModelOptions(language: 'go'),
      caret: caret,
    );
    addTearDown(m.dispose);
    return m;
  }

  void type(CodeModel m, String text) => m.run((s) => insertText(s, text));

  test('read-only refuses every editing command and keeps the document '
      'identical', () {
    final m = open(_blocks(3), caret: const CodePos(1, 2))..readOnly = true;
    final doc = m.doc;
    const unit = IndentUnit.tabs();
    final commands = <Command>[
      (s) => insertText(s, 'x'),
      (s) => deleteBy(s, Unit.grapheme, forward: false),
      (s) => insertNewlineAndIndent(s, indent: unit),
      (s) => indentLines(s, unit),
      (s) => outdentLines(s, unit, tabSize: 4),
      (s) => toggleLineComment(s, LanguageProfile.forLanguage('go')),
      transpose,
      (s) => killToLineEnd(s)?.tr,
      (s) => yank(s, 'y'),
      openLine,
    ];
    for (final c in commands) {
      expect(m.run(c), isFalse);
      expect(identical(m.doc, doc), isTrue);
    }
    expect(m.run((s) => moveBy(s, Unit.line, forward: true)), isTrue);
  });

  // CM1.
  test('clean is content equality with the saved snapshot', () {
    final m = open('abc');
    final saved = m.doc;
    m.markSaved(saved);
    type(m, 'x');
    expect(m.isClean, isFalse);
    m.run((s) => deleteBy(s, Unit.grapheme, forward: false));
    expect(m.isClean, isTrue);
    type(m, 'y');
    m.undo();
    expect(m.isClean, isTrue);
    type(m, 'z');
    m.markSaved(saved);
    expect(m.isClean, isFalse);
  });

  // CM2.
  test('an external change maps caret and folds', () {
    final m = open(_blocks(12), caret: const CodePos(20, 0))..scanFolds();
    executor.flush();
    m
      ..fold(40)
      ..fold(44)
      ..applyExternal([
        (fromLine: 0, toLine: 0, rawLines: ['one\n', 'two\n', 'three\n']),
      ]);
    expect(m.doc.posAt(m.selection.primary.head).line, 23);
    expect(m.folds.at(43), isNotNull);
    m.applyExternal([
      (fromLine: 48, toLine: 49, rawLines: ['\tchanged on disk\n']),
    ]);
    expect(m.folds.at(47), isNotNull, reason: 'folded until the next scan');
  });

  // CM3.
  test('nothing from outside lands mid-composition', () {
    final m = open('ab');
    m.dispatch(
      m.state.update(
        changes: ChangeSet(const [Change(2, 2, 'に')], 2),
        composing: const CodeRange(2, 3),
        event: EditEvent.compose,
        addToHistory: false,
      ),
    );
    expect(m.isComposing, isTrue);
    expect(
      () => m.applyExternal([
        (fromLine: 0, toLine: 1, rawLines: ['x']),
      ]),
      throwsStateError,
    );
    expect(() => m.replaceAll('x'), throwsStateError);
  });

  // CM4.
  test('read-only flips live', () {
    final m = open(_blocks(4))..scanFolds();
    executor.flush();
    type(m, 'q');
    m.fold(4);
    final doc = m.doc;
    final selection = m.selection;
    final folds = m.folds;
    m.readOnly = true;
    expect(identical(m.doc, doc), isTrue);
    expect(m.selection, selection);
    expect(identical(m.folds, folds), isTrue);
    expect(m.canUndo, isTrue);
    m.readOnly = false;
    expect(m.undo(), isTrue);
  });

  // CM5.
  // K18: a re-read splices only the lines that changed, so the view
  // lays out only those again.
  test('a re-read splices only the changed lines', () {
    final lines = [for (var i = 0; i < 40; i++) 'line $i'];
    final m = open('${lines.join('\r\n')}\r\n');
    final updates = <CodeUpdate>[];
    m.addListener(updates.add);
    lines[20] = 'line 20 changed';
    m.replaceAll('${lines.join('\r\n')}\r\n');
    lines
      ..[5] = 'five'
      ..insert(6, 'six')
      ..[30] = 'thirty';
    m.replaceAll('${lines.join('\r\n')}\r\n');
    expect(
      [for (final u in updates) u.splices.list],
      [
        [const LineSplice(20, 1, 1)],
        [const LineSplice(5, 25, 26)],
      ],
    );
    expect(m.doc.toRawString(), '${lines.join('\r\n')}\r\n');
    expect(m.doc.lineEnding(30), LineEnding.crlf);
  });

  test('a re-read keeps the place', () {
    final lines = [for (var i = 0; i < 3000; i++) 'line $i'];
    final m = open(lines.join('\n'), caret: const CodePos(2000, 3));
    lines[1000] = 'line 1000 changed';
    CoreStats.reset();
    m.replaceAll(lines.join('\n'));
    expect(m.doc.posAt(m.selection.primary.head), const CodePos(2000, 3));
    expect(CoreStats.linesCompared, lessThanOrEqualTo(2 * 3000));
    type(m, 'k');
    final caret = m.selection;
    m.replaceAll(m.doc.toRawString().replaceAll('\n', '\r\n'));
    expect(m.selection, caret);
    expect(m.canUndo, isTrue);
    expect(m.doc.lineEnding(0), LineEnding.crlf);
  });

  // CM6.
  test('one transaction, one update', () {
    final m = open('abc');
    final updates = <CodeUpdate>[];
    m.addListener(updates.add);
    type(m, 'x');
    expect(updates, hasLength(1));
    expect(updates.single.docChanged, isTrue);
    expect(updates.single.version, m.version);
    m.removeListener(updates.add);
    type(m, 'y');
    expect(updates, hasLength(1));
  });

  // The view reveals the caret after a command, not after a host's
  // selection (B.5.3).
  test('an update carries whether the caret is revealed', () {
    final m = open('abc\ndef');
    final updates = <CodeUpdate>[];
    m
      ..addListener(updates.add)
      ..run((s) => moveBy(s, Unit.document, forward: true))
      ..dispatch(m.state.update(selection: CodeSelection.caret(1)));
    expect([for (final u in updates) u.scrollIntoView], [true, false]);
  });

  // CM7.
  test('kept folds wait for the first scan', () {
    final doc = CodeDocument.fromRaw(_blocks(3));
    KeptFold kept(int header) => KeptFold(
      header,
      header + 2,
      fnv1a32(doc.lineText(header).trim()),
      fnv1a32(doc.lineText(header + 1).trim()),
    );
    final m =
        open(
            _blocks(3),
            options: CodeModelOptions(language: 'go', folds: [kept(0)]),
          )
          ..restoreFolds([kept(4)])
          ..restoreFolds([kept(8)]);
    expect(m.folds.blocks, isEmpty);
    m.scanFolds();
    executor.flush();
    expect(m.folds.blocks.map((b) => b.header), [8]);
  });

  // CM8.
  test('fold changes notify', () {
    final m = open(_blocks(3))..scanFolds();
    executor.flush();
    final updates = <CodeUpdate>[];
    void expectOneFoldUpdate(String what) {
      expect(updates, hasLength(1), reason: what);
      final u = updates.single;
      expect(u.foldsChanged, isTrue, reason: what);
      expect(u.changes.isEmpty, isTrue, reason: what);
      expect(identical(u.before, u.after), isTrue, reason: what);
      updates.clear();
    }

    m
      ..addListener(updates.add)
      ..toggleFold(0);
    expectOneFoldUpdate('toggle');
    m.foldAll();
    expectOneFoldUpdate('fold all');
    m.replaceAll(_blocks(3).replaceFirst('func f2() {', 'func f2()'));
    updates.clear();
    m.scanFolds();
    executor.flush();
    for (final u in updates) {
      expect(u.foldsChanged, isTrue);
      expect(u.changes.isEmpty, isTrue);
      expect(identical(u.before, u.after), isTrue);
    }
    expect(updates, hasLength(1));
  });

  // CM9.
  test('late host folds map or drop', () async {
    final source = _LateSource();
    final m = open(
      _blocks(3),
      options: CodeModelOptions(language: 'go', foldSources: [source]),
    )..scanFolds();
    executor.flush();
    final (_, first) = source.calls.first;
    type(m, 'line\n');
    m
      ..run((s) => moveBy(s, Unit.document, forward: false))
      ..run((s) => insertText(s, 'top\n'));
    first.complete([const FoldRange(4, 6, FoldKind.host)]);
    await pumpEventQueue();
    executor.flush();
    expect(m.foldRanges.startingAt(6)?.kind, FoldKind.host);

    final other = _LateSource();
    m
      ..scanFolds()
      ..foldSources = [other];
    final (_, stale) = source.calls.last;
    stale.complete([const FoldRange(0, 1, FoldKind.host)]);
    await pumpEventQueue();
    expect(m.foldRanges.startingAt(0)?.kind, isNot(FoldKind.host));
  });

  // EX7 through the model, the seam B-API-12 builds on.
  test('a syntax set later reaches the worker and its spans the listener', () {
    final m = open(_blocks(20));
    final spans = <SpansResult>[];
    m.onSpans = spans.add;
    executor.flush();
    expect(spans, isEmpty);
    m
      ..syntax = _oneSpan
      ..hint(0, 79);
    executor.flush();
    expect(m.syntax, same(_oneSpan));
    expect(spans, isNotEmpty);
    expect(spans.every((r) => r.version == m.version), isTrue);
    expect(CoreStats.workerFullTexts, 1);
    expect(CoreStats.engineBuilds, 1);

    m.onSpans = null;
    final before = spans.length;
    m.syntax = null;
    executor.flush();
    expect(spans.length, before);
  });
}
