import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../../support/widget/folds.dart';
import '../../support/widget/paint.dart';
import '../../support/widget/rows.dart';
import '../../support/widget/surface.dart';
import '../support/fonts.dart';

// Folds over text that is not one narrow row a line (B.8.2, B.8.4): a
// Markdown file in Japanese and English drawn with the CJK subset (VM
// only: it reads font files), and Go whose header and body hold long
// lines that wrap, one of them chunked (B.2.6). The chip follows the
// header's last glyph on its last row, the closer comes right under it,
// the rows hidden are exactly the hidden lines' rows, and the gutter and
// text keep their x.

/// Markdown with ranges `0→10` (the title), `4→7` (the second part) and
/// `9→10` (the last) (invented).
const _notes =
    '# 読み込みの本\n' // 0
    '\n' // 1
    '日本語の文と English words が一つの行に入る。とても長い文がまだあって、小さい時は '
    '二つの行になる。The rest of the line is plain English text.\n' // 2
    '\n' // 3
    '## 二つ目の章 and more\n' // 4
    '\n' // 5
    '東京 and 京, 二つの名前\n' // 6
    '- `value` は数字: 42\n' // 7
    '\n' // 8
    '## 後書き\n' // 9
    '後の行。'; // 10

/// Go whose header wraps over several rows, with a chunked line of
/// [_long] units inside its body: range `0→3`.
String _goLong() =>
    'func reader(${'alpha int, ' * 30}omega int) int {\n' // 0
    '\tcount := 1\n' // 1
    '\tlabel := "${'abcdefghij' * (_long ~/ 10)}"\n' // 2
    '\treturn count\n' // 3
    '}\n' // 4
    'var tail = 1'; // 5

/// Units in the chunked line: over 4,096, so it is cut (B.2.6).
const int _long = 6000;

/// The test theme with the CJK subset as the code's fallback.
Future<CodeTextTheme> _cjkTheme(WidgetTester t) async {
  final fonts = (await t.runAsync(loadTestFonts))!;
  return testTheme(text: testText.copyWith(fontFamilyFallback: fonts.fallback));
}

/// A view of [raw] in [language] with [theme], its ranges scanned.
Future<CodeTextController> _scanned(
  WidgetTester t,
  String raw,
  String language,
  CodeTextTheme theme, {
  Size size = testSurface,
}) async {
  final c = testController(raw, language: language);
  await pumpCode(t, c, theme: theme, size: size);
  await settleWork(t);
  return c;
}

/// The chip rects painted in [fill].
List<Rect> _chips(WidgetTester t, Color fill) => rectsIn(recordPaint(t), fill);

/// The rows the lines from [first] to [last] take.
int _rowsOf(CodeTextController c, int first, int last) {
  final rows = modelOf(c).rows;
  var n = 0;
  for (var l = first; l <= last; l++) {
    n += rows.ownRows(l);
  }
  return n;
}

void main() {
  // A Japanese heading's chip sits after its wide glyphs; a wrapped
  // Japanese line inside the title's fold hides with all its rows.
  testWidgets('folds in Japanese and English text', (t) async {
    final theme = await _cjkTheme(t);
    final c = await _scanned(
      t,
      _notes,
      'markdown',
      theme,
      size: const Size(420, 1020),
    );
    expect(c.foldRanges.startingAt(4)?.lastHidden, 7);
    expect(c.foldRanges.startingAt(0)?.lastHidden, 10);
    final g = codeBox(t).geometry!;
    final textLeft = g.textLeft;
    final fold = g.gutter.fold;
    final rows = modelOf(c).rows;
    expect(rows.ownRows(2), greaterThan(1), reason: 'line 2 wraps');

    expect(c.fold(4), isTrue);
    await t.pump();
    final header = pieceOf(t, 4)!;
    for (final hidden in [5, 6, 7]) {
      expect(pieceOf(t, hidden), isNull, reason: 'line $hidden hides');
    }
    expect(rowY(t, 8), header.top + 17);
    // The heading's last glyph is wide: the chip follows its measured
    // width, which is wider than its units in narrow cells.
    final chip = _chips(t, theme.foldChip).single;
    final narrow = codeBox(t).metrics!.narrowAdvance;
    expect(header.layout.widthPx, greaterThan(18 * narrow));
    expect(chip.left, textLeft + header.layout.widthPx + 4);
    expect(chip.center.dy, header.top + 17 / 2);
    expect(codeBox(t).geometry!.textLeft, textLeft, reason: 'no shift');
    expect(codeBox(t).geometry!.gutter.fold, fold);

    // The title's fold hides the wrapped line with every row it had.
    final total = rows.totalRows;
    final inside = _rowsOf(c, 1, 3) + 1 + _rowsOf(c, 8, 10);
    expect(c.fold(0), isTrue);
    await t.pump();
    expect(rows.totalRows, total - inside);
    expect(pieceOf(t, 2), isNull);
    expect(_chips(t, theme.foldChip), hasLength(1), reason: 'the outer');
    expect(rows.totalRows, rows.ownRows(0));

    c.unfoldAll();
    await t.pump();
    expect(rows.totalRows, total + 3, reason: 'line 4 opened too');
    expect(rowY(t, 2), rowY(t, 1) + 17);
  });

  // A header that wraps over rows: the chevron on its first row, the chip
  // after its last row's glyphs, the closer under that row; the chunked
  // line inside hides with every row of every chunk.
  testWidgets('folds over a wrapped long line', (t) async {
    final theme = await _cjkTheme(t);
    final c = await _scanned(t, _goLong(), 'go', theme);
    expect(c.foldRanges.startingAt(0)?.lastHidden, 3);
    final rows = modelOf(c).rows;
    final own = rows.ownRows(0);
    expect(own, greaterThan(2), reason: 'the header wraps');
    expect(rows.longLine(2), isNotNull, reason: 'line 2 is chunked');
    final hiddenRows = _rowsOf(c, 1, 3);
    final total = rows.totalRows;
    final top = rowY(t, 0);

    expect(c.fold(0), isTrue);
    await t.pump();
    final chipRow = rows.displayRows(0) - own;
    expect(rows.totalRows, total - hiddenRows);
    expect(rowY(t, 0), top, reason: 'the header holds');
    expect(rowY(t, 4), top + (own + chipRow) * 17, reason: 'the closer');
    for (final hidden in [1, 2, 3]) {
      expect(pieceOf(t, hidden), isNull, reason: 'line $hidden hides');
    }
    // The chip on the header's last row (or the row under it), after
    // that row's glyphs.
    final header = pieceOf(t, 0)!;
    final chip = _chips(t, theme.foldChip).single;
    final g = codeBox(t).geometry!;
    expect(chip.center.dy, header.top + (own - 1 + chipRow) * 17 + 17 / 2);
    if (chipRow == 0) {
      expect(chip.left, g.textLeft + header.layout.endX + 4);
    } else {
      expect(chip.left, g.textLeft);
    }
    // The folded chevron on the header's first row, in the fold column.
    final chevrons = strokesIn(recordPaint(t), theme.foldChevronFolded);
    expect(chevrons, hasLength(1));
    expect(chevrons.single.center.dx, closeTo(g.gutter.fold.center.dx, 1));
    expect(chevrons.single.center.dy, closeTo(top + 17 / 2, 1));

    expect(c.unfold(0), isTrue);
    await t.pump();
    expect(rows.totalRows, total);
    expect(rowY(t, 1), top + own * 17);
  });
}
