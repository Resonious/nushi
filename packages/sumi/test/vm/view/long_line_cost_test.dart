import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/surface.dart';

/// A fresh controller of [raw] and its first frame on a surface whose
/// text area is [columns] narrow cells wide, wrapped (unwrapped when
/// [columns] is null), counted from the controller's creation: a probe
/// view of one line measures the gutter and the advance first.
Future<CodeTextController> _firstFrameAt(
  WidgetTester t,
  String raw,
  int? columns,
) async {
  var width = testSurface.width;
  if (columns != null) {
    final probe = testController('x');
    await pumpCode(t, probe, wrap: false);
    final box = codeBox(t);
    width = box.geometry!.gutter.right + columns * box.metrics!.narrowAdvance;
    await t.pumpWidget(const SizedBox());
    testExecutor.flush();
  }
  CodeTextStats.reset();
  CodeText.debugDeterministicCaret = true;
  final c = testController(raw);
  await pumpCode(
    t,
    c,
    wrap: columns != null,
    size: Size(width, testSurface.height),
  );
  return c;
}

void main() {
  group('B-LONG', () {
    // B-LONG-1, K13: a 2 MB line is laid out by chunks only.
    testWidgets('chunks only', (t) async {
      final raw = oneLine(2000000);
      for (final columns in [40, 100, 160, null]) {
        await _firstFrameAt(t, raw, columns);
        final pieces = codeBox(t).rowsInView.pieces;
        for (final p in pieces) {
          expect(p.layout.length, lessThanOrEqualTo(2048));
        }
        expect(CodeTextStats.linesShaped, greaterThan(0));
        if (columns == null) {
          expect(CodeTextStats.linesShaped, lessThanOrEqualTo(2));
          // Sideways to the middle: the chunks under the text area only.
          final h = horizontalOf(t);
          h.jumpTo(h.maxScrollExtent / 2);
          CodeTextStats.linesShaped = 0;
          await t.pump();
          expect(CodeTextStats.linesShaped, inInclusiveRange(1, 2));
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
      final big = await _firstFrameAt(t, oneLine(5 << 20), 20);
      final index = modelOf(big).rows;
      expect(index.totalRows, greaterThan(65535));
      expect(index.totalRows, index.longLine(0)!.rows);
    });
  });
}
