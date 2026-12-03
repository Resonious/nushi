import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/rows.dart';
import '../../support/widget/surface.dart';

/// [n] lines that each wrap over two rows at the surface's width, so
/// measured rows differ from the estimate, all of one length, so a screen
/// holds as many lines anywhere in any file.
String _wrapping(int n) =>
    [for (var i = 0; i < n; i++) _wrappingLine(_three(i))].join('\n');

/// One line of [_wrapping], numbered [k].
String _wrappingLine(String k) =>
    'final item$k = ${List.filled(20, 'part$k').join(' + ')};';

/// [i]'s last three digits.
String _three(int i) => (i % 1000).toString().padLeft(3, '0');

/// One screen of scrolling from the middle of [raw]; the counters of the
/// scroll and whether the anchor held.
Future<({int shaped, int writes, int reads})> _screen(
  WidgetTester t,
  String raw, {
  bool wrap = true,
}) async {
  final c = testController(raw);
  await pumpCode(t, c, wrap: wrap);
  final v = verticalOf(t);
  v.jumpTo(v.maxScrollExtent / 2);
  await t.pump();
  CodeTextStats.reset();
  CodeText.debugDeterministicCaret = true;
  v.jumpTo(v.pixels + testSurface.height);
  await t.pump();
  final top = c.place.topLine;
  final y = rowY(t, top);
  await t.pump();
  expect(rowY(t, top), y, reason: 'the anchor holds');
  expect(CodeTextStats.layoutCycles, lessThanOrEqualTo(2));
  return (
    shaped: CodeTextStats.linesShaped,
    writes: CoreStats.indexWrites,
    reads: CoreStats.indexReads,
  );
}

void main() {
  group('B-SCROLL', () {
    // B-SCROLL-1, K4: one screen shapes at most V + 1 new lines.
    testWidgets('anchor holds', (t) async {
      final wrapped = await _screen(t, _wrapping(3000));
      expect(wrapped.shaped, lessThanOrEqualTo(surfaceRows + 1));
      // b = 13 for 3,000 lines' blocks: each measured line writes at most
      // 1 + 2b.
      expect(wrapped.writes, lessThanOrEqualTo(wrapped.shaped * (1 + 2 * 13)));
      final flat = await _screen(t, codeLines(3000), wrap: false);
      expect(flat.shaped, lessThanOrEqualTo(surfaceRows + 1));
    });

    // B-SCROLL-2, K4: the same scroll costs the same at 100 times the
    // lines, but for the b term.
    testWidgets('independent of size', (t) async {
      final small = await _screen(t, _wrapping(3000));
      final big = await _screen(t, _wrapping(300000));
      expect(big.shaped, small.shaped);
      // The b term: a measured line's 2b writes (RW2), b = 13 at 300,000
      // lines' blocks against 6 at 3,000.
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
