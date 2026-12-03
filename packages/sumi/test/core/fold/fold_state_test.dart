import 'dart:math';
import 'dart:typed_data';

import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// Ranges of one version from (header, lastHidden) pairs, all brackets.
FoldRanges _ranges(int version, List<(int, int)> pairs) =>
    FoldRanges.fromArrays(
      version,
      Int32List.fromList([for (final p in pairs) p.$1]),
      Int32List.fromList([for (final p in pairs) p.$2]),
      Uint8List.fromList([for (final _ in pairs) FoldKind.bracket.index]),
    );

/// `func f0() {` blocks of three body lines and a closer, [n] of them.
String _blocks(int n, {String prefix = 'f'}) => [
  for (var i = 0; i < n; i++)
    '${i == 0 ? '' : '\n'}func $prefix$i() {\n\tbody $i a\n\tbody $i b\n}',
].join();

void main() {
  setUp(CoreStats.reset);

  // FD1.
  test('folds through edits', () {
    final doc = CodeDocument.fromRaw(_blocks(4));
    final folded = FoldState.empty.fold(
      const FoldRange(4, 6, FoldKind.bracket),
      doc,
    );
    ChangeSet at(int offset, String text) =>
        ChangeSet([Change(offset, offset, text)], doc.length);

    final inside = at(doc.lineStart(5) + 1, 'x');
    expect(
      folded.map(inside, doc, inside.apply(doc), external: false).isEmpty,
      isTrue,
    );
    final above = at(0, 'new line\n');
    final shifted = folded.map(above, doc, above.apply(doc), external: false);
    expect(shifted.at(5), isNotNull);
    expect(shifted.at(5)!.lastHidden, 7);
    final header = at(doc.lineStart(4) + 4, 'X');
    expect(
      folded.map(header, doc, header.apply(doc), external: false).at(4),
      isNotNull,
    );
    final disk = at(doc.lineStart(5) + 1, 'y');
    final kept = folded.map(disk, doc, disk.apply(doc), external: true);
    expect(kept.at(4), isNotNull);
    expect(kept.isHidden(5), isTrue);
  });

  // FD2.
  test('landing inside a fold opens it', () {
    final doc = CodeDocument.fromRaw(_blocks(3));
    final folded = FoldState.empty
        .fold(const FoldRange(0, 2, FoldKind.bracket), doc)
        .fold(const FoldRange(4, 6, FoldKind.bracket), doc);
    final inside = CodeSelection.caret(doc.lineStart(5));
    final opened = folded.revealing(inside, doc);
    expect(opened.at(4), isNull);
    expect(opened.at(0), isNotNull);
    final visible = CodeSelection.single(
      SelectionRange(doc.lineStart(3), doc.lineStart(4)),
    );
    expect(folded.revealing(visible, doc).blocks.length, 2);
  });

  // FD3.
  test('a new scan keeps or opens', () {
    final doc = CodeDocument.fromRaw(_blocks(3));
    var state = FoldState.empty
        .fold(const FoldRange(0, 2, FoldKind.bracket), doc)
        .fold(const FoldRange(4, 6, FoldKind.bracket), doc);
    state = state.check(_ranges(1, [(0, 1), (8, 10)]), doc);
    expect(state.at(0)!.lastHidden, 1);
    expect(state.at(4), isNull);
    final pending = state.restore(
      [KeptFold(8, 10, fnv1a32('func f2() {'), fnv1a32('body 2 a'))],
      doc,
      FoldRanges.none,
    );
    expect(pending.pending, hasLength(1));
    final applied = pending.check(_ranges(2, [(0, 2), (8, 10)]), doc);
    expect(applied.pending, isEmpty);
    expect(applied.at(8), isNotNull);
  });

  // FD4.
  test('kept folds re-anchor by hash', () {
    final pad = List.filled(150, 'filler line').join('\n');
    final base = _blocks(1, prefix: 'twin');
    final doc = CodeDocument.fromRaw('$pad\n$base\n${_blocks(1, prefix: 'g')}');
    final kept = KeptFold(0, 2, fnv1a32('func twin0() {'), fnv1a32('body 0 a'));
    final ranges = _ranges(1, [(150, 152), (154, 156)]);
    final moved = FoldState.empty.restore([kept], doc, ranges);
    expect(moved.at(150), isNotNull);

    final twins = CodeDocument.fromRaw(
      'func twin0() {\n\tother\n\tbody\n}\n$base',
    );
    final picked = FoldState.empty.restore(
      [kept.withHeader(2)],
      twins,
      _ranges(1, [(0, 2), (4, 6)]),
    );
    expect(picked.at(4), isNotNull);
    expect(picked.at(0), isNull);

    // A nearer twin with another body does not take it: ten twins with
    // bodies plant(0..9), the one at line 6 folded, two lines added on
    // top, so its old line 6 now heads plant(1)'s twin.
    final ten = [for (var i = 0; i < 10; i++) 'func twin() {\n\tplant($i)\n}']
        .join('\n');
    final tenRanges = [for (var i = 0; i < 10; i++) (2 + 3 * i, 3 + 3 * i)];
    KeptFold twinAt(int header, int body) => KeptFold(
      header,
      header + 1,
      fnv1a32('func twin() {'),
      fnv1a32('plant($body)'),
    );
    final shifted = FoldState.empty.restore(
      [twinAt(6, 2)],
      CodeDocument.fromRaw('added\nadded\n$ten'),
      _ranges(1, tenRanges),
    );
    expect([for (final b in shifted.blocks) b.header], [8]);
    // Two folded twins, three lines added: both keep their own bodies.
    final three = FoldState.empty.restore(
      [twinAt(3, 1), twinAt(9, 3)],
      CodeDocument.fromRaw('added\nadded\nadded\n$ten'),
      _ranges(1, [for (final (h, l) in tenRanges) (h + 1, l + 1)]),
    );
    expect([for (final b in three.blocks) b.header], [6, 12]);

    final far = List.filled(250, 'filler line').join('\n');
    final gone = FoldState.empty.restore(
      [kept],
      CodeDocument.fromRaw('$far\n$base'),
      _ranges(1, [(250, 252)]),
    );
    expect(gone.isEmpty, isTrue);
  });

  // FD10.
  test('restore before a scan waits for it', () {
    final doc = CodeDocument.fromRaw(_blocks(3));
    final kept = [
      KeptFold(4, 6, fnv1a32('func f1() {'), fnv1a32('body 1 a')),
      KeptFold(8, 10, fnv1a32('func f2() {'), fnv1a32('body 2 a')),
    ];
    final waiting = FoldState.empty.restore(kept, doc, FoldRanges.none);
    expect(waiting.pending, kept);
    expect(waiting.blocks, isEmpty);
    final ranges = _ranges(1, [(0, 2), (4, 6), (8, 10)]);
    final checked = waiting.check(ranges, doc);
    final direct = FoldState.empty.restore(kept, doc, ranges);
    expect(checked.blocks.toList(), direct.blocks.toList());
  });

  // A.9: the runs the row index reads are exactly the hidden lines.
  test('hidden runs are the hidden lines', () {
    final r = Random(5);
    final doc = CodeDocument.fromRaw(codeLines(400));
    var folds = FoldState.empty;
    for (var i = 0; i < 300; i++) {
      final h = r.nextInt(398);
      folds = r.nextInt(3) == 0
          ? folds.unfoldHolding(h + 1)
          : folds.fold(
              FoldRange(h, min(399, h + 1 + r.nextInt(30)), FoldKind.indent),
              doc,
            );
      final a = r.nextInt(400);
      final b = min(399, a + r.nextInt(120));
      final runs = <int>{};
      var previous = a - 1;
      folds.eachHiddenRun(a, b, (x, y) {
        expect(x, greaterThan(previous), reason: 'op $i: runs in order');
        expect(y, inInclusiveRange(x, b), reason: 'op $i');
        previous = y;
        for (var l = x; l <= y; l++) {
          runs.add(l);
        }
      });
      expect(runs, {
        for (var l = a; l <= b; l++)
          if (folds.isHidden(l)) l,
      }, reason: 'op $i');
    }
  });
}

extension on KeptFold {
  KeptFold withHeader(int header) =>
      KeptFold(header, header + lastHidden - this.header, headHash, bodyHash);
}
