import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// A package line, then `func fN() {` blocks of two body lines and a closer.
String _blocks(int n) => [
  'package a',
  for (var i = 0; i < n; i++) 'func f$i() {\n\tbody $i a\n\tbody $i b\n}',
].join('\n');

void main() {
  late SyncExecutor executor;
  setUp(() {
    CoreStats.reset();
    executor = SyncExecutor();
    debugDefaultExecutor = executor;
  });

  CodeModel open(String raw, {CodeModelOptions? options}) {
    final m = CodeModel(
      raw,
      options: options ?? const CodeModelOptions(language: 'go'),
    );
    addTearDown(m.dispose);
    return m;
  }

  CodeModel scanned(String raw) {
    final m = open(raw)..scanFolds();
    executor.flush();
    return m;
  }

  KeptFold keep(CodeDocument doc, int header, int lastHidden) => KeptFold(
    header,
    lastHidden,
    fnv1a32(doc.lineText(header).trim()),
    fnv1a32(doc.lineText(header + 1).trim()),
  );

  // A.8.5, FD1: typing on a folded header keeps the fold, even when a
  // scan of an older version lands after the keystroke.
  test('a late scan keeps a fold whose header was typed on', () {
    // Big enough that the scan takes several steps.
    final m = scanned(_blocks(4000));
    expect(m.toggleFold(1), isTrue);
    m
      ..run((s) => s.update(selection: CodeSelection.caret(s.doc.lineEnd(9))))
      ..run((s) => insertText(s, 'y'))
      ..scanFolds();
    CoreStats.reset();
    while (CoreStats.foldScanUnits == 0) {
      expect(executor.runOne(), isTrue);
    }
    m
      ..run((s) => s.update(selection: CodeSelection.caret(s.doc.lineEnd(1))))
      ..run((s) => insertText(s, 'x'));
    executor.flush();
    expect(m.folds.at(1), isNotNull);
  });

  // A.8.5 row 1, B.8.4: text from disk inserted at a folded header's line
  // start pushes the fold down; it stays folded.
  test('lines from disk above a folded header keep it folded', () {
    final raw = _blocks(2);
    final m = scanned(raw);
    expect(m.toggleFold(1), isTrue);
    m.replaceAll(raw.replaceFirst('package a\n', 'package a\nfunc g() {}\n'));
    expect(m.folds.at(2), isNotNull);
    expect(m.folds.pending, isEmpty);
    expect(m.folds.isHidden(3), isTrue);
  });

  test('a line deleted from disk above a folded header keeps it folded', () {
    final raw = _blocks(2);
    final m = scanned(raw);
    expect(m.toggleFold(5), isTrue);
    m.replaceAll(raw.replaceFirst('}\nfunc f1', 'func f1'));
    expect(m.folds.at(4), isNotNull);
    expect(m.folds.pending, isEmpty);
  });

  // A.13: kept folds restored before a scan wait in folds.pending, and a
  // save before the scan keeps them.
  test('kept folds restored before a scan are pending and kept', () {
    final doc = CodeDocument.fromRaw(_blocks(3));
    final first = keep(doc, 1, 3);
    final m = open(
      _blocks(3),
      options: CodeModelOptions(language: 'go', folds: [first]),
    );
    expect(m.folds.pending, [first]);
    expect(m.keptFolds, [first]);
    final later = keep(doc, 5, 7);
    m.restoreFolds([later]);
    expect(m.folds.pending, [later]);
    expect(m.keptFolds, [later]);
    m.scanFolds();
    executor.flush();
    expect(m.folds.pending, isEmpty);
    expect(m.folds.blocks.map((b) => b.header), [5]);
  });

  test('kept folds still pending move with edits', () {
    final doc = CodeDocument.fromRaw(_blocks(3));
    final m = open(
      _blocks(3),
      options: CodeModelOptions(language: 'go', folds: [keep(doc, 5, 7)]),
    )..run((s) => insertText(s, 'top\n'));
    expect(m.keptFolds.single.header, 6);
    m.scanFolds();
    executor.flush();
    expect(m.folds.blocks.map((b) => b.header), [6]);
  });

  // A.13, CM8: a fold that moves the caret out of its body notifies once.
  test('folding over the caret notifies once', () {
    final updates = <CodeUpdate>[];
    final m = scanned(_blocks(2))
      ..run((s) => s.update(selection: CodeSelection.caret(s.doc.lineStart(2))))
      ..addListener(updates.add);
    expect(m.fold(2), isTrue);
    expect(updates, hasLength(1));
    final u = updates.single;
    expect(u.foldsChanged, isTrue);
    expect(u.selectionChanged, isTrue);
    expect(u.changes.isEmpty, isTrue);
    expect(u.after.selection, CodeSelection.caret(m.doc.lineEnd(1)));
    expect(u.after, same(m.state));
    expect(m.folds.at(1), isNotNull);
  });

  // A.8.5, B-D9: a break typed, pasted or undone at a folded header's end
  // (or inside its line) opens the fold first, in a fold-only update of
  // its own, then lands; one at the header's line start pushes the fold
  // down folded.
  test('a break under a folded header opens it first', () {
    final updates = <CodeUpdate>[];
    final m = scanned(_blocks(2))..addListener(updates.add);
    expect(m.toggleFold(1), isTrue);
    updates.clear();
    m
      ..run((s) => s.update(selection: CodeSelection.caret(s.doc.lineEnd(1))))
      ..run((s) => insertText(s, '\n'));
    expect(m.folds.isEmpty, isTrue);
    expect(updates.map((u) => (u.foldsChanged, u.docChanged)), [
      (false, false),
      (true, false),
      (false, true),
    ]);
    expect(m.doc.lineText(2), '');
    expect(m.doc.lineText(3), '\tbody 0 a');

    m.scanFolds();
    executor.flush();
    expect(m.toggleFold(1), isTrue);
    m
      ..run((s) => s.update(selection: CodeSelection.caret(s.doc.lineStart(1))))
      ..run((s) => insertText(s, 'x\n'));
    expect(m.folds.at(2), isNotNull, reason: 'pushed down, still folded');

    m
      ..run((s) => s.update(selection: CodeSelection.caret(s.doc.lineEnd(2))))
      ..run((s) => insertText(s, 'tail'));
    expect(m.folds.at(2), isNotNull, reason: 'typing on the header');
    m
      ..run(
        (s) => s.update(selection: CodeSelection.caret(s.doc.lineStart(2) + 4)),
      )
      ..run((s) => insertText(s, '\n'));
    expect(m.folds.isEmpty, isTrue, reason: 'a break inside the header');
    expect(m.undo(), isTrue);
    m.scanFolds();
    executor.flush();
    expect(m.toggleFold(2), isTrue);
    expect(m.undo(), isTrue, reason: 'undo of the typed tail');
    expect(m.folds.at(2), isNotNull);
    expect(m.redo(), isTrue);
    expect(m.folds.at(2), isNotNull);
  });
}
