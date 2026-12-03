import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';

/// Applies seeded ops alike to the `TextModel` oracle and to a `CodeModel`
/// (A.15), as TextModel's comment states each op. Lane (i)'s model, fuzz
/// and incremental tests share it.
final class Driver {
  /// A pair over [raw], indenting by [indent] at tab size [tabSize].
  new(String raw, {this.indent = const IndentUnit.spaces(4), this.tabSize = 4})
    : oracle = TextModel(raw, indent: indent, tabSize: tabSize),
      executor = SyncExecutor() {
    model = CodeModel(
      raw,
      options: CodeModelOptions(indent: indent, tabSize: tabSize),
      executor: executor,
    );
  }

  /// The indent unit both use.
  final IndentUnit indent;

  /// The tab size both use.
  final int tabSize;

  /// The oracle.
  final TextModel oracle;

  /// The model's executor: run only when a test flushes it.
  final SyncExecutor executor;

  /// The model under test.
  late final CodeModel model;

  /// The document and selection at ComposeStart, and the composition's
  /// changes since.
  ({CodeDocument doc, CodeSelection selection, ChangeSet? composed})?
  _beforeCompose;

  static String _logical(String s) =>
      s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  /// Applies [op] to both.
  void apply(Op op) {
    final composing = oracle.composing != null;
    oracle.apply(op);
    final composeOp = op is ComposeUpdate || op is Commit || op is Cancel;
    // The oracle ignores every other op while composing, and these three
    // when not.
    if (composing != composeOp) return;
    final m = model;
    final text = m.doc.text;
    void change(int from, int to, String insert) => m.dispatch(
      m.state.update(
        changes: ChangeSet([Change(from, to, insert)], m.doc.length),
      ),
    );
    switch (op) {
      case Insert(:final at, text: final t):
        final p = resolveOffset(text, at);
        if (t.isNotEmpty) change(p, p, _logical(t));
      case Delete(:final from, :final to):
        final a = resolveOffset(text, from);
        final b = resolveOffset(text, to);
        if (a != b) change(a < b ? a : b, a < b ? b : a, '');
      case Replace(:final from, :final to, text: final t):
        final a = resolveOffset(text, from);
        final b = resolveOffset(text, to);
        if (a != b || t.isNotEmpty) {
          change(a < b ? a : b, a < b ? b : a, _logical(t));
        }
      case TypeGrapheme(:final grapheme):
        m.run((s) => insertText(s, grapheme));
      case Newline():
        m.run((s) => insertNewlineAndIndent(s, indent: indent));
      case Indent():
        m.run((s) => indentLines(s, indent));
      case Outdent():
        m.run((s) => outdentLines(s, indent, tabSize: tabSize));
      case Paste(text: final t):
        m.run((s) => insertText(s, t, event: EditEvent.paste));
      case MoveCaret(:final at):
        final p = resolveOffset(text, at);
        _select(SelectionRange.caret(p));
      case SetSelection(:final anchor, :final head):
        _select(
          SelectionRange(
            resolveOffset(text, anchor),
            resolveOffset(text, head),
          ),
        );
      case Undo():
        m.undo();
      case Redo():
        m.redo();
      case ComposeStart():
        _beforeCompose = (doc: m.doc, selection: m.selection, composed: null);
      case ComposeUpdate(text: final t):
        _compose(t, done: false);
      case Commit(text: final t):
        _compose(t, done: true);
        _beforeCompose = null;
      case Cancel():
        // Undoes the composition's changes, which keeps the endings of the
        // breaks it replaced.
        final before = _beforeCompose!;
        final composed = before.composed;
        if (composed != null) {
          m.dispatch(
            m.state.update(
              changes: composed.invert(before.doc),
              selection: before.selection,
              clearComposing: true,
              event: EditEvent.compose,
              addToHistory: false,
            ),
          );
        }
        _beforeCompose = null;
      case External():
        m.applyExternal([
          op.resolve(m.doc.lineCount),
        ], history: ExternalHistory.clear);
      case Fold(:final line):
        scan();
        _followCaret(() => m.fold(resolveLine(line, m.doc.lineCount)));
      case Unfold(:final line):
        m.unfold(resolveLine(line, m.doc.lineCount));
      case Save():
        m.markSaved(m.doc);
    }
  }

  /// Scans the model's folds and lands every result.
  void scan() => _followCaret(() {
    model.scanFolds();
    executor.flush();
  });

  /// Runs [action], a fold change. The oracle knows no folds, so when the
  /// model moved a caret the fold would hide (`CodeModel`'s class
  /// comment), the oracle takes the same selection and, as for any
  /// selection change, ends its typing group (a Save does only that).
  void _followCaret(void Function() action) {
    final before = model.selection;
    action();
    final after = model.selection.primary;
    if (model.selection == before) return;
    oracle
      ..selection = (after.anchor, after.head)
      ..apply(const Save());
  }

  void _select(SelectionRange range) => model.dispatch(
    model.state.update(
      selection: CodeSelection.single(range),
      event: EditEvent.select,
    ),
  );

  void _compose(String t, {required bool done}) {
    final m = model;
    final range = m.state.composing ?? m.selection.primary.range;
    final insert = _logical(t);
    final end = range.start + insert.length;
    final set = ChangeSet([
      Change(range.start, range.end, insert),
    ], m.doc.length);
    final before = _beforeCompose!;
    final composed = before.composed;
    _beforeCompose = (
      doc: before.doc,
      selection: before.selection,
      composed: composed == null ? set : composed.compose(set),
    );
    m.dispatch(
      m.state.update(
        changes: set,
        selection: CodeSelection.caret(end),
        composing: done ? null : CodeRange(range.start, end),
        clearComposing: done,
        event: EditEvent.compose,
        addToHistory: done,
      ),
    );
  }

  /// Null when the model agrees with the oracle (raw text, selection, undo
  /// and redo availability), else what differs.
  String? mismatch() {
    final m = model;
    if (m.doc.toRawString() != oracle.raw) return 'text';
    final (a, h) = oracle.selection;
    final p = m.selection.primary;
    if (p.anchor != a || p.head != h) {
      return 'selection (${p.anchor}, ${p.head}) != ($a, $h)';
    }
    if (m.canUndo != oracle.undo.isNotEmpty) return 'canUndo';
    if (m.canRedo != oracle.redo.isNotEmpty) return 'canRedo';
    return null;
  }

  /// Applies [ops] in order; the index and mismatch of the first op after
  /// which the two differ, or null.
  (int, String)? run(List<Op> ops) {
    for (var i = 0; i < ops.length; i++) {
      apply(ops[i]);
      final wrong = mismatch();
      if (wrong != null) return (i, wrong);
    }
    return null;
  }
}
