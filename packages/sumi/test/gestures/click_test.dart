import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

void main() {
  group('clicks', () {
    // B-MOUSE-1: a full-width glyph's left half puts the caret before it,
    // its right half after.
    testWidgets('wide halves', (t) async {
      final c = testController('漢字 and text');
      await pumpCode(t, c);
      final wide = codeBox(t).metrics!.wideAdvance;
      await click(t, globalAt(t, 0, 0, dx: wide * 0.25));
      expect(c.selection.primary.head, 0);
      await click(t, globalAt(t, 0, 0, dx: wide * 0.75));
      expect(c.selection.primary.head, 1);
      await click(t, globalAt(t, 0, 1, dx: wide * 0.6));
      expect(c.selection.primary.head, 2);
    });

    // B-SEL-6: a click right of a wrapped row's text puts the caret at
    // its end, drawn on that row.
    testWidgets('click right of a wrapped row', (t) async {
      final long = List.filled(60, 'word').join(' ');
      final c = testController('$long\nnext');
      await pumpCode(t, c, size: const Size(400, 300));
      final piece = codeBox(t).rowsInView.pieces.first;
      expect(piece.rows, greaterThan(1));
      final box = codeBox(t);
      await click(t, box.localToGlobal(Offset(390, piece.top + 8)));
      final head = c.selection.primary;
      expect(head.bias, CaretBias.upstream);
      expect(piece.layout.caretRect(head.head, CaretBias.upstream).top, 0);
      expect(head.head, lessThan(long.length));
    });
  }, skip: 'lane (c)');
}
