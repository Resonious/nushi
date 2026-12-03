import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/testing.dart';

import '../support/widget/fakes.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-CACHE', () {
    // B-CACHE-1: held paragraphs and units stay bounded; evicted and
    // detached paragraphs are disposed.
    testWidgets('bounded and disposed', (t) async {
      const n = 300000;
      final c = testController(codeLines(n));
      // A find query active: every line carries a hit, so every line in
      // view also holds a hit ink paragraph.
      final marks = FakeMarks({
        for (var l = 0; l < n; l++) l: [(0, 1)],
      });
      await pumpCode(t, c, marks: [marks]);
      final box = codeBox(t);
      final seen = <ui.Paragraph>{};

      void check(String when) {
        final cache = box.debugMeasurer!.debugCache!;
        expect(cache.paragraphs, lessThanOrEqualTo(1500), reason: when);
        expect(cache.units, lessThanOrEqualTo(2000000), reason: when);
        final held = <ui.Paragraph>{};
        for (final e in cache.debugEntries) {
          held
            ..add(e.plain)
            ..addAll(e.ink.values.whereType<ui.Paragraph>());
        }
        for (final p in seen.difference(held)) {
          expect(p.debugDisposed, isTrue, reason: '$when: evicted');
        }
        seen.addAll(held);
      }

      final v = box.vertical as ScrollPosition;
      for (var i = 0; i < 300; i++) {
        v.jumpTo(v.maxScrollExtent * i / 299);
        await t.pump();
        check('jump $i');
      }
      for (final at in [0.0, 0.5, 1.0]) {
        v.jumpTo(v.maxScrollExtent * at);
        await t.pump();
        for (var step = 0; step < 200; step++) {
          final to = (v.pixels + 3 * 17).clamp(0.0, v.maxScrollExtent);
          v.jumpTo(at == 1.0 ? v.maxScrollExtent - step * 17.0 : to);
          await t.pump();
          check('wheel at $at step $step');
        }
      }
      await t.pumpWidget(const SizedBox());
      for (final p in seen) {
        expect(p.debugDisposed, isTrue, reason: 'detached');
      }
    });
  }, skip: 'lane (a)');
}
