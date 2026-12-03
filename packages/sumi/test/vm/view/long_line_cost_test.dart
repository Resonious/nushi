import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/surface.dart';

/// A surface whose text area is [columns] narrow cells wide.
Future<void> _pumpAt(WidgetTester t, CodeTextController c, int? columns) async {
  await pumpCode(t, c, wrap: false);
  final box = codeBox(t);
  final width = columns == null
      ? testSurface.width
      : box.geometry!.gutter.right + columns * box.metrics!.narrowAdvance;
  CodeTextStats.reset();
  CodeText.debugDeterministicCaret = true;
  await pumpCode(
    t,
    c,
    wrap: columns != null,
    size: Size(width, testSurface.height),
  );
}

void main() {
  group('B-LONG', () {
    // B-LONG-1, K13: a 2 MB line is laid out by chunks only.
    testWidgets('chunks only', (t) async {
      for (final columns in [40, 100, 160, null]) {
        final c = testController(oneLine(2000000));
        await _pumpAt(t, c, columns);
        final pieces = codeBox(t).rowsInView.pieces;
        for (final p in pieces) {
          expect(p.layout.length, lessThanOrEqualTo(2048));
        }
        if (columns == null) {
          expect(CodeTextStats.linesShaped, lessThanOrEqualTo(2));
        } else {
          expect(
            CodeTextStats.unitsShaped,
            lessThanOrEqualTo(columns * surfaceBudget + 4096),
            reason: '$columns columns',
          );
        }
        await t.pumpWidget(const SizedBox());
      }

      // K13: a 5 MiB line at 20 columns has more rows than 16 bits hold,
      // counted exactly.
      final big = testController(oneLine(5 << 20));
      await _pumpAt(t, big, 20);
      final index = modelOf(big).rows;
      expect(index.totalRows, greaterThan(65535));
      expect(index.totalRows, index.longLine(0)!.rows);
    });
  }, skip: 'lane (a)');
}
