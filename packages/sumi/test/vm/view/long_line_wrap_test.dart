import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/layout/code_paragraph.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/surface.dart';
import '../support/fonts.dart';

/// A line broken only by width: letters with no space.
String _unbroken(int units) =>
    ('abcdefghij' * (units ~/ 10 + 1)).substring(0, units);

/// A line of words whose chunk edges all fall after a space, the one place
/// the cutter finds: words of 3 to 9 letters.
String _words(int units) {
  final b = StringBuffer();
  final random = math.Random(7);
  while (b.length < units) {
    b
      ..write('qrstuvwxy'.substring(0, 3 + random.nextInt(7)))
      ..write(' ');
  }
  return b.toString().substring(0, units - 1).padRight(units, 'z');
}

/// Each row's columns seen so far, start to end, as the view drew it.
final class _Rows {
  new(this.line);

  final String line;
  final Map<int, int> ends = {};

  /// Reads every row of line 0 inside the viewport through hit tests (a
  /// row's start from far left, its end from far right): rows in view
  /// follow on from each other, and a row seen before kept its columns.
  void read(WidgetTester t) {
    final box = codeBox(t);
    final g = box.geometry!;
    final lh = g.lineHeight;
    final rows = <int>{};
    for (final p in box.rowsInView.pieces) {
      for (var r = 0; r < p.rows; r++) {
        final top = p.top + r * lh;
        if (top >= 0 && top + lh <= g.size.height) rows.add(p.row + r);
      }
    }
    final sorted = rows.toList()..sort();
    int? before;
    for (final row in sorted) {
      final y = g.rowTop(row) + lh / 2;
      final start = box.hitTextAt(Offset(-1000, y))!.offset;
      final end = box.hitTextAt(Offset(1e6, y))!.offset;
      expect(end, greaterThan(start), reason: 'row $row is empty');
      if (before != null) {
        expect(start, before, reason: 'row $row starts where the last ended');
      }
      final had = ends[start];
      expect(had ?? end, end, reason: 'row from $start was $had, now $end');
      ends[start] = end;
      before = end;
    }
  }

  /// The rows seen, chained from the line's start: they reach its end,
  /// so together they hold the line, each unit once.
  List<(int, int)> chain() {
    final out = <(int, int)>[];
    var at = 0;
    while (at < line.length) {
      final end = ends[at];
      if (end == null) fail('no row seen starting at $at');
      out.add((at, end));
      at = end;
    }
    expect(out.map((r) => line.substring(r.$1, r.$2)).join(), line);
    return out;
  }
}

/// The row starts of [line] laid out as one paragraph at the view's wrap
/// width: what rows read from the line's start must equal (B.2.4).
Set<int> _oneParagraphStarts(WidgetTester t, String line) {
  final box = codeBox(t);
  final g = box.geometry!;
  final styles = CodeStyles(box.theme, box.metrics!);
  final p = styles.build(line, const [], width: g.wrapWidth);
  final lh = g.lineHeight;
  final rows = (p.height / lh).round();
  final starts = {
    for (var r = 0; r < rows; r++)
      p.getPositionForOffset(Offset(0, (r + 0.5) * lh)).offset,
  };
  p.dispose();
  return starts;
}

/// Scrolls [by] pixels a step, reading the rows of each frame, until the
/// offset stops moving.
Future<void> _scrollThrough(WidgetTester t, _Rows rows, double by) async {
  final v = verticalOf(t);
  for (var i = 0; i < 1000; i++) {
    final at = v.pixels;
    v.jumpTo((at + by).clamp(0, v.maxScrollExtent));
    await t.pump();
    rows.read(t);
    if (v.pixels == at) return;
  }
  fail('the scroll did not end');
}

void main() {
  // B.2.4 (ruling 2026-12-03): a wrapped long line's rows fill the width
  // across chunk edges, as if the line were one paragraph, and every
  // unit of it is on exactly one row whatever way the view got there.
  group('wrapped long line', () {
    Future<(CodeTextController, double)> open(
      WidgetTester t,
      String line,
    ) async {
      final fonts = (await t.runAsync(loadTestFonts))!;
      expect(fonts.code, testFamily);
      final c = testController(line);
      await pumpCode(t, c);
      final step = (surfaceRows - 4) * codeBox(t).geometry!.lineHeight;
      return (c, step);
    }

    for (final (name, make) in [('unbroken', _unbroken), ('words', _words)]) {
      testWidgets('$name: read down from the start', (t) async {
        final line = make(30000);
        final (_, step) = await open(t, line);
        final rows = _Rows(line)..read(t);
        await _scrollThrough(t, rows, step);
        final starts = _oneParagraphStarts(t, line);
        for (final (start, _) in rows.chain()) {
          expect(starts, contains(start), reason: 'a row starts at $start');
        }
        expect(rows.chain(), hasLength(starts.length));
      });

      testWidgets('$name: read up from the end', (t) async {
        final line = make(30000);
        final (_, step) = await open(t, line);
        verticalOf(t).jumpTo(verticalOf(t).maxScrollExtent);
        await t.pump();
        final rows = _Rows(line)..read(t);
        await _scrollThrough(t, rows, -step);
        rows.chain();
        if (name == 'unbroken') {
          final starts = _oneParagraphStarts(t, line);
          expect(rows.chain().map((r) => r.$1).toSet(), starts);
        }
      });

      testWidgets('$name: goTo the middle, then both ways', (t) async {
        final line = make(30000);
        final (c, step) = await open(t, line);
        c.goTo(0, column: line.length ~/ 2);
        await t.pump();
        final rows = _Rows(line)..read(t);
        final middle = verticalOf(t).pixels;
        await _scrollThrough(t, rows, -step);
        verticalOf(t).jumpTo(middle);
        await t.pump();
        rows.read(t);
        await _scrollThrough(t, rows, step);
        rows.chain();
        if (name == 'unbroken') {
          final starts = _oneParagraphStarts(t, line);
          expect(rows.chain().map((r) => r.$1).toSet(), starts);
        }
      });

      testWidgets('$name: a resize in the middle', (t) async {
        final line = make(30000);
        final (c, _) = await open(t, line);
        c.goTo(0, column: line.length ~/ 2);
        await t.pump();
        await pumpCode(t, c, size: const Size(700, 1020));
        final step = (surfaceRows - 4) * codeBox(t).geometry!.lineHeight;
        final rows = _Rows(line)..read(t);
        final middle = verticalOf(t).pixels;
        await _scrollThrough(t, rows, step);
        verticalOf(t).jumpTo(middle);
        await t.pump();
        rows.read(t);
        await _scrollThrough(t, rows, -step);
        rows.chain();
        if (name == 'unbroken') {
          final starts = _oneParagraphStarts(t, line);
          expect(rows.chain().map((r) => r.$1).toSet(), starts);
        }
      });
    }

    // The cost bounds hold: a goTo into the middle of a 2,000,000-unit
    // line lays out the chunks around it, never the line.
    testWidgets('goTo the middle of a 2 MB line is bounded', (t) async {
      final line = oneLine(2000000);
      final (c, _) = await open(t, line);
      CodeTextStats.reset();
      c.goTo(0, column: line.length ~/ 2);
      await t.pump();
      expect(CodeTextStats.unitsShaped, lessThanOrEqualTo(16 * 2048));
      expect(CodeTextStats.layoutCycles, lessThanOrEqualTo(2));
    });
  });
}
