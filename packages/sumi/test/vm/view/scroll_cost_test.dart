import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/rows.dart';
import '../../support/widget/surface.dart';

/// [n] lines of seven 20-unit words that each take one row more than
/// the estimate at the surface's width (2 estimated, 3 laid out), all of
/// one length, so a screen holds as many lines anywhere in any file.
String _wrapping(int n) =>
    [for (var i = 0; i < n; i++) _wrappingLine(_three(i))].join('\n');

/// One line of [_wrapping], numbered [k].
String _wrappingLine(String k) =>
    [for (var j = 0; j < 7; j++) ('part$j$k' * 4).substring(0, 20)].join(' ');

/// [i]'s last three digits.
String _three(int i) => (i % 1000).toString().padLeft(3, '0');

/// One screen of scrolling from the middle of [raw], down or [up]; the
/// counters of the scroll. The line the layout anchors on keeps the
/// screen y the scroll gave it: down, the row at the new offset as the
/// index had it before the frame; up, the old top line moved down by a
/// screen, held while the lines above it are measured (a correction,
/// `corrected`).
Future<({int shaped, int writes, int reads, bool corrected})> _screen(
  WidgetTester t,
  String raw, {
  bool wrap = true,
  bool up = false,
}) async {
  final c = testController(raw);
  await pumpCode(t, c, wrap: wrap);
  final v = verticalOf(t);
  v.jumpTo((v.maxScrollExtent / 2).roundToDouble());
  await t.pump();
  final index = modelOf(c).rows;
  final oldTop = c.place.topLine;
  final oldY = rowY(t, oldTop);
  CodeTextStats.reset();
  CodeText.debugDeterministicCaret = true;
  final delta = up ? -testSurface.height : testSurface.height;
  v.jumpTo(v.pixels + delta);
  final int line;
  final double y;
  if (up) {
    (line, y) = (oldTop, oldY - delta);
  } else {
    final row = (v.pixels / 17).floor();
    final at = index.cursorAtRow(row);
    (line, y) = (at.cursor.line, (row - at.rowInLine) * 17 - v.pixels);
  }
  await t.pump();
  expect(rowY(t, line), y, reason: 'the anchor holds');
  expect(CodeTextStats.layoutCycles, lessThanOrEqualTo(2));
  return (
    shaped: CodeTextStats.linesShaped,
    writes: CoreStats.indexWrites,
    reads: CoreStats.indexReads,
    corrected: CodeTextStats.layoutCycles == 2,
  );
}

void main() {
  group('B-SCROLL', () {
    // B-SCROLL-1, K4: one screen shapes at most V + 1 new lines, and the
    // anchor holds, also through a correction.
    testWidgets('anchor holds', (t) async {
      final raw = _wrapping(3000);
      final wrapped = await _screen(t, raw);
      expect(wrapped.shaped, lessThanOrEqualTo(surfaceRows + 1));
      // b = 13 for 3,000 lines' blocks: each measured line writes at most
      // 1 + 2b.
      expect(wrapped.writes, lessThanOrEqualTo(wrapped.shaped * (1 + 2 * 13)));
      // Up, the lines above the old top were never measured: each takes
      // a row more than estimated, and the frame corrects for them.
      final upward = await _screen(t, raw, up: true);
      expect(upward.corrected, isTrue);
      expect(upward.shaped, lessThanOrEqualTo(surfaceRows + 1));
      final flat = await _screen(t, codeLines(3000), wrap: false);
      expect(flat.shaped, lessThanOrEqualTo(surfaceRows + 1));
    });

    // B-SCROLL-2, K4: the same scroll costs the same at 100 times the
    // lines, but for the b term, wrapped and unwrapped (so maxLinePx
    // reads cannot grow with the file).
    testWidgets('independent of size', (t) async {
      for (final up in [false, true]) {
        final small = await _screen(t, _wrapping(3000), up: up);
        final big = await _screen(t, _wrapping(300000), up: up);
        expect(big.shaped, small.shaped);
        // The b term: a measured line's 2b writes (RW2), b = 13 at
        // 300,000 lines' blocks against 6 at 3,000.
        expect(
          big.writes - small.writes,
          lessThanOrEqualTo(big.shaped * 2 * 13),
        );
        expect(big.reads - small.reads, lessThanOrEqualTo(4 * 2 * 4));
      }
      final small = await _screen(t, codeLines(3000), wrap: false);
      final big = await _screen(t, codeLines(300000), wrap: false);
      expect(big.shaped, small.shaped);
      expect(big.writes - small.writes, lessThanOrEqualTo(big.shaped * 2 * 13));
      expect(big.reads - small.reads, lessThanOrEqualTo(4 * 2 * 4));
    });

    // B-CACHE-3: a repaint with no change builds nothing.
    testWidgets('repaint builds nothing', (t) async {
      final c = testController(codeLines(3000));
      await pumpCode(t, c);
      CodeTextStats.paragraphsBuilt = 0;
      codeBox(t).markNeedsPaint();
      await t.pump();
      codeBox(t).markNeedsLayout();
      await t.pump();
      expect(CodeTextStats.paragraphsBuilt, 0);
      expect(CodeTextStats.inkParagraphsBuilt, 0);
    });
  });
}
