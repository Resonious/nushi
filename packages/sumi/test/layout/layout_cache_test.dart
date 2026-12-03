import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/display/line_display.dart';
import 'package:sumi/src/layout/layout_cache.dart';
import 'package:sumi/sumi.dart' show CodeTextStats;
import 'package:sumi/testing.dart';

import '../support/widget/fakes.dart';
import '../support/widget/surface.dart';

/// A laid-out entry of [text], built the way layout builds one.
CacheEntry _entry(String text) {
  final b = ui.ParagraphBuilder(ui.ParagraphStyle())..addText(text);
  return CacheEntry(
    key: CacheKey(
      text: text,
      spanVersion: 0,
      tabSize: 4,
      width: null,
      theme: testTheme(),
      fontSize: 12,
      startCells: 0,
    ),
    display: LineDisplay.of(text, tabSize: 4),
    plain: b.build()..layout(const ui.ParagraphConstraints(width: 1e7)),
    rows: 1,
    widthPx: 0,
  );
}

void main() {
  group('LayoutCache', () {
    test('evicts by the clock and disposes what goes', () {
      final cache = LayoutCache(maxParagraphs: 3);
      final made = [for (var i = 0; i < 5; i++) _entry('line $i')];
      for (var i = 0; i < 3; i++) {
        cache
          ..nextFrame()
          ..put(i, 0, made[i]);
      }
      // Line 0 was used again, so line 1 is the first without a second
      // chance.
      cache
        ..nextFrame()
        ..entryFor(0, 0, made[0].key)
        ..nextFrame()
        ..put(3, 0, made[3]);
      expect(cache.paragraphs, 3);
      expect(made[1].plain.debugDisposed, isTrue);
      expect(made[0].plain.debugDisposed, isFalse);
      expect(cache.units, 3 * 'line 0'.length);
      cache.dispose();
      for (final e in made.take(4)) {
        expect(e.plain.debugDisposed, isTrue);
      }
      made[4].plain.dispose();
    });

    test("keeps the frame's own entries over its bounds", () {
      final cache = LayoutCache(maxParagraphs: 1)..nextFrame();
      final a = _entry('alpha');
      final b = _entry('beta');
      cache
        ..put(0, 0, a)
        ..put(1, 0, b);
      expect(cache.paragraphs, 2);
      expect(a.plain.debugDisposed, isFalse);
      cache
        ..nextFrame()
        ..evict();
      expect(cache.paragraphs, 1);
      expect(a.plain.debugDisposed, isTrue);
      cache.dispose();
    });

    test('ink counts and goes with its entry', () {
      final cache = LayoutCache()..nextFrame();
      final a = _entry('alpha');
      final ink = _entry('alpha').plain;
      cache.put(0, 0, a);
      expect(cache.setInk(0, 0, a, 0xFFFFE58F, ink), isTrue);
      expect(cache.setInk(0, 0, a, 0xFFB6D7FF, null), isTrue);
      expect(cache.paragraphs, 2);
      expect(cache.units, 10);
      expect(cache.setInk(1, 0, a, 0xFFFFE58F, null), isFalse);
      cache.dispose();
      expect(ink.debugDisposed, isTrue);
    });

    test('re-keys through a change and drops what it touched', () {
      final cache = LayoutCache()..nextFrame();
      final made = [for (var i = 0; i < 5; i++) _entry('line $i')];
      for (var i = 0; i < 5; i++) {
        cache.put(i, 0, made[i]);
      }
      // Line 2 became three lines.
      cache.rekey(LineSplices(const [LineSplice(2, 1, 3)]));
      expect(CodeTextStats.cacheRekeys, 3);
      expect(cache.entryFor(1, 0, made[1].key), same(made[1]));
      expect(cache.entryFor(2, 0, made[2].key), isNull);
      expect(cache.entryFor(5, 0, made[3].key), same(made[3]));
      expect(cache.entryFor(6, 0, made[4].key), same(made[4]));
      // Dropped paragraphs live until the next layout starts.
      expect(made[2].plain.debugDisposed, isFalse);
      cache.nextFrame();
      expect(made[2].plain.debugDisposed, isTrue);
      cache
        ..drop(5)
        ..nextFrame();
      expect(made[3].plain.debugDisposed, isTrue);
      expect(cache.paragraphs, 3);
      cache.dispose();
    });
    // B.2.7: a spans landing drops each posted line's entries by visiting
    // only that line's slots, also while a long line's chunks are held,
    // then and after a re-key moved them.
    test('drops a line by its own slots', () {
      final cache = LayoutCache()..nextFrame();
      final chunks = [for (var k = 0; k < 8; k++) _entry('chunk $k')];
      for (var k = 0; k < 8; k++) {
        cache.put(900, k, chunks[k]);
      }
      final lines = [for (var i = 0; i < 400; i++) _entry('line $i')];
      for (var i = 0; i < 400; i++) {
        cache.put(i, 0, lines[i]);
      }
      cache.debugDropVisits = 0;
      for (var i = 0; i < 400; i++) {
        cache.drop(i);
      }
      expect(cache.debugDropVisits, 400);
      cache
        ..rekey(LineSplices(const [LineSplice(0, 1, 2)]))
        ..debugDropVisits = 0
        ..drop(901)
        ..nextFrame();
      expect(cache.debugDropVisits, 1 + 7);
      expect(cache.paragraphs, 0);
      for (final e in chunks) {
        expect(e.plain.debugDisposed, isTrue);
      }
      cache.dispose();
    });
  });

  group('B-CACHE', () {
    // B-CACHE-1: held paragraphs and units stay bounded; evicted and
    // detached paragraphs are disposed.
    testWidgets('bounded and disposed', (t) async {
      const n = 300000;
      final c = testController(codeLines(n));
      // A find query active: every line carries a hit, and the theme's
      // code does not read on the hit fill, so every line in view also
      // holds a hit ink paragraph.
      final marks = FakeMarks({
        for (var l = 0; l < n; l++) l: [(0, 1)],
      });
      await pumpCode(t, c, marks: [marks], theme: contrastTheme());
      final box = codeBox(t);
      final seen = <ui.Paragraph>{};

      var inks = 0;
      var peak = 0;
      void check(String when) {
        final cache = box.debugMeasurer!.debugCache!;
        final ink = cache.debugEntries.where(
          (e) => e.ink.values.nonNulls.isNotEmpty,
        );
        expect(ink.length, greaterThan(0), reason: '$when: ink held');
        inks = math.max(inks, ink.length);
        peak = math.max(peak, cache.paragraphs);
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
      // Ink paragraphs count against the bound: plain and ink together
      // filled it.
      expect(inks, greaterThan(surfaceBudget));
      expect(peak, greaterThan(1500 - 2 * surfaceBudget));
      await t.pumpWidget(const SizedBox());
      for (final p in seen) {
        expect(p.debugDisposed, isTrue, reason: 'detached');
      }
    });
  });
}
