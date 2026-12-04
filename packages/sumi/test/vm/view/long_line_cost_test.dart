import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/highlight/highlight_job.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../highlight/engines.dart';
import '../../support/widget/editing.dart';
import '../../support/widget/keys.dart';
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

  group('B-LONG-2', () {
    // Typing one character in a 2 MB line shapes at most two chunks and
    // copies at most one chunk's units (TX8).
    testWidgets('type in a long line', (t) async {
      final c = await pumpEditable(
        t,
        oneLine(2000000),
        caret: 1000000,
        wrap: false,
      );
      CodeTextStats.unitsShaped = 0;
      CoreStats.unitsCopied = 0;
      await typeText(t, 'q');
      expect(c.document.length, 2000001);
      expect(CodeTextStats.unitsShaped, lessThanOrEqualTo(2 * 2048));
      expect(CoreStats.unitsCopied, lessThanOrEqualTo(4096));
      expect(CoreStats.unitsJoined, 0);
    });
  });

  group('long line scans', () {
    // Opening a 2 MB line with a language, and the typing pause after a
    // key, scan folds and highlight without joining the line: the fold
    // scan reads it chunk by chunk (A-D24).
    testWidgets('open and pause join nothing', (t) async {
      final c = await pumpEditable(
        t,
        oneLine(2000000),
        caret: 100000,
        wrap: false,
        language: 'go',
        syntax: recordingLimited,
      );
      await settleWork(t);
      expect(CoreStats.unitsJoined, 0, reason: 'open');
      // The scan reads the line's leading whitespace, not its length.
      expect(CoreStats.foldScanUnits, lessThan(4096));
      await typeText(t, 'k');
      await t.pump(const Duration(milliseconds: 300));
      await settleWork(t);
      expect(c.document.length, 2000001);
      expect(CoreStats.unitsJoined, 0, reason: 'pause');
    });
  });

  group('K24', () {
    // A 2 MB line with a language, editable, the caret where the spans
    // are: 100 each of typing, Backspace, ←, ⌥→ (Ctrl+→ on Linux), ⌥⌫
    // (Ctrl+Backspace) and a double-click join nothing, and scan cells and
    // rewrite spans only in the chunks the key's edit meets (one, or two
    // at a chunk's edge), and shape at most two chunks a key; every engine
    // call, as the worker's answers land between keys, stays within the
    // highlight window.
    testWidgets('editing keys in a long line', (t) async {
      final mac = defaultTargetPlatform == TargetPlatform.macOS;
      final c = await pumpEditable(
        t,
        oneLine(2000000),
        caret: 100000,
        wrap: false,
        language: 'go',
        syntax: recordingLimited,
      );
      await settleWork(t);
      engineCalls.clear();
      final spans = highlightsOf(c);
      List<LineSpans?> spansNow() => [
        for (var k = 0; k < c.document.lineChunks(0).length; k++)
          spans.spansAt(0, k),
      ];
      expect(spansNow().whereType<LineSpans>(), isNotEmpty);
      Future<void> counted(Future<void> Function() key) async {
        final cells = CoreStats.cellScanUnits;
        final shaped = CodeTextStats.unitsShaped;
        final joined = CoreStats.unitsJoined;
        final before = spansNow();
        await key();
        expect(CoreStats.unitsJoined - joined, 0);
        // An edit at a chunk's edge meets the chunk on each side: its
        // cells are scanned and its spans remapped in both (K24 counts one
        // chunk, the spec's bound for an edit inside a chunk).
        expect(CoreStats.cellScanUnits - cells, lessThanOrEqualTo(2 * 4096));
        expect(CodeTextStats.unitsShaped - shaped, lessThanOrEqualTo(4096));
        final after = spansNow();
        var rewritten = 0;
        for (var k = 0; k < after.length && k < before.length; k++) {
          if (!identical(after[k], before[k])) rewritten++;
        }
        expect(rewritten, lessThanOrEqualTo(2));
      }

      for (var i = 0; i < 100; i++) {
        await counted(() => typeText(t, 'k'));
        await counted(() => press(t, LogicalKeyboardKey.backspace));
        await counted(() => press(t, LogicalKeyboardKey.arrowLeft));
        await counted(
          () =>
              press(t, LogicalKeyboardKey.arrowRight, alt: mac, control: !mac),
        );
        await counted(
          () => press(t, LogicalKeyboardKey.backspace, alt: mac, control: !mac),
        );
        await counted(() async {
          final box = codeBox(t);
          final at = box.localToGlobal(Offset(box.size.width / 2, 8));
          await t.tapAt(at);
          await t.pump(const Duration(milliseconds: 50));
          await t.tapAt(at);
          await t.pump(const Duration(milliseconds: 500));
        });
        // The typing pause passed: the worker answers between keys.
        if (i % 10 == 9) await settleWork(t);
      }
      expect(c.document.lineCount, 1);
      expect(engineCalls, isNotEmpty);
      for (final (_, units) in engineCalls) {
        expect(units, lessThanOrEqualTo(HighlightJob.windowUnits));
      }
    }, variant: macAndLinux);
  });
}
