import 'package:sumi/core.dart';
import 'package:sumi/src/work/doc_worker.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

void main() {
  setUp(CoreStats.reset);

  // CH5.
  test('a caret move changes no version', skip: 'lane (b)', () {
    final state = CodeState(doc: CodeDocument.fromRaw('abc\ndef'));
    final tr = state.update(
      selection: CodeSelection.caret(5),
      event: EditEvent.select,
    );
    expect(tr.docChanged, isFalse);
    expect(identical(tr.after.doc, state.doc), isTrue);
    expect(tr.after.version, state.version);
    final typed = tr.after.update(
      changes: ChangeSet(const [Change(5, 5, 'x')], state.doc.length),
      event: EditEvent.type,
    );
    expect(typed.after.version, state.version + 1);
  });

  // Conventions: every value class compares by value.
  test('value types compare by value', () {
    void same(Object a, Object b) {
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    }

    same(const CodePos(1, 2), const CodePos(1, 2));
    expect(const CodePos(1, 2), isNot(const CodePos(2, 1)));
    expect(const CodePos(1, 9).compareTo(const CodePos(2, 0)), isNegative);
    expect(const CodePos(3, 1).compareTo(const CodePos(3, 0)), isPositive);
    same(const CodeRange(1, 4), const CodeRange(1, 4));
    same(const CodeRange.collapsed(3), const CodeRange(3, 3));
    same(
      const SelectionRange(1, 5, goalX: 2.5),
      const SelectionRange(1, 5, goalX: 2.5),
    );
    expect(
      const SelectionRange(1, 5),
      isNot(const SelectionRange(1, 5, bias: CaretBias.upstream)),
    );
    expect(
      const SelectionRange(1, 5),
      isNot(const SelectionRange(1, 5, goalX: 1)),
    );
    same(
      CodeSelection.caret(4),
      const CodeSelection.single(SelectionRange.caret(4)),
    );
    same(
      const FoldRange(1, 3, FoldKind.bracket),
      const FoldRange(1, 3, FoldKind.bracket),
    );
    expect(
      const FoldRange(1, 3, FoldKind.bracket),
      isNot(const FoldRange(1, 3, FoldKind.indent)),
    );
    same(
      const FoldedBlock(1, 3, FoldKind.indent, 7, 8),
      const FoldedBlock(1, 3, FoldKind.indent, 7, 8),
    );
    same(const KeptFold(1, 3, 7, 8), const KeptFold(1, 3, 7, 8));
    same(const IndentUnit.spaces(2), const IndentUnit.spaces(2));
    expect(const IndentUnit.tabs().width, 0);
    expect(const IndentUnit.tabs(), isNot(const IndentUnit.spaces(0)));
    same(
      const DocSettings(tabSize: 2, language: 'go'),
      const DocSettings(tabSize: 2, language: 'go'),
    );
  });
}
