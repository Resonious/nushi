import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _lane = 'lane (i)';

void main() {
  late SyncExecutor executor;
  setUp(() {
    CoreStats.reset();
    executor = SyncExecutor();
    debugDefaultExecutor = executor;
  });

  // TX7.
  test('clean check builds no string', skip: _lane, () {
    final m = CodeModel(codeLines(300000));
    addTearDown(m.dispose);
    m.markSaved(m.doc);
    CoreStats.reset();
    for (var i = 0; i < 1000; i++) {
      m.run((s) => insertText(s, 'k'));
      expect(m.isClean, isFalse);
    }
    expect(CoreStats.unitsJoined, 0);
    expect('${m.doc}', isNot(contains('func')));
    expect(m.doc.toString().length, lessThan(100));
    expect(CoreStats.unitsJoined, 0);
  });

  // K12.
  test('a save walks each leaf once', skip: _lane, () {
    final raw = codeLines(60000);
    final m = CodeModel(raw);
    addTearDown(m.dispose);
    CoreStats.reset();
    final saved = m.doc.rawChunks().length;
    expect(saved, greaterThan(0));
    expect(CoreStats.unitsJoined, 0);
    expect(CoreStats.leafVisits, m.doc.leafCount);
  });

  // K22, the package part.
  test("replaceAll's counted cost", skip: _lane, () {
    final lines = [for (var i = 0; i < 10000; i++) 'value $i'];
    final m = CodeModel(lines.join('\n'));
    addTearDown(m.dispose);
    m.markSaved(m.doc);
    CoreStats.reset();
    m.replaceAll([for (final l in lines) '  $l'].join('\n'));
    expect(CoreStats.linesCompared, lessThanOrEqualTo(2 * 10000));
    m.run((s) => insertText(s, 'k'));
    final caret = m.selection;
    CoreStats.reset();
    m.replaceAll(m.doc.toRawString().replaceAll('\n', '\r\n'));
    expect(CoreStats.linesCompared, lessThanOrEqualTo(2 * 10000));
    expect(m.selection, caret);
    expect(m.canUndo, isTrue);
  });

  // K28.
  test('clean check after a merge', skip: _lane, () {
    final m = CodeModel(codeLines(100000));
    addTearDown(m.dispose);
    m
      ..run((s) => insertText(s, 'dirty'))
      ..applyExternal([
        (fromLine: 50000, toLine: 50001, rawLines: ['merged\n']),
      ])
      ..markSaved(m.doc);
    final depth = m.doc.depth;
    for (var i = 0; i < 1000; i++) {
      CoreStats.reset();
      final clean =
          (m..run(
                (s) => i.isEven
                    ? insertText(s, 'q')
                    : deleteBy(s, Unit.grapheme, forward: false),
              ))
              .isClean;
      expect(clean, i.isOdd);
      expect(CoreStats.leafVisits, lessThanOrEqualTo(2 * (depth + 2)));
    }
  });
}
