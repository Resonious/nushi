import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/highlight/highlight_job.dart';
import 'package:sumi/src/work/sliced_executor.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/editing.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';
import 'engines.dart';

/// A hand-driven schedule for a SlicedExecutor: each tick runs when the
/// test says.
final class _Ticks {
  final List<void Function()> queue = [];

  void schedule(void Function() task) => queue.add(task);

  /// Runs the queued ticks until none is left, at most [limit].
  void drain({int limit = 100000}) {
    for (var i = 0; i < limit && queue.isNotEmpty; i++) {
      queue.removeAt(0)();
    }
    expect(queue, isEmpty, reason: 'ran $limit ticks');
  }
}

/// Style 2 for the lines from one starting `/*` to one ending `*/`, as a
/// block comment reads only with the lines above it; style 1 otherwise.
final class _Comments implements SyntaxEngine {
  const new();

  @override
  int? get wholePassLimit => null;

  @override
  LineTokenizer? get lineTokenizer => null;

  @override
  List<LineSpans?> highlightLines(List<String> lines) {
    var inside = false;
    return [
      for (final l in lines)
        () {
          if (l.startsWith('/*')) inside = true;
          final style = inside ? 2 : 1;
          if (l.endsWith('*/')) inside = false;
          return l.isEmpty ? null : Uint32List.fromList([0, l.length, style]);
        }(),
    ];
  }
}

SyntaxEngine _comments(String language) => const _Comments();

void main() {
  setUp(engineCalls.clear);

  group('B-HL', () {
    // B-HL-4: the view's window comes before the whole pass; at a typing
    // pause both run again; a read-only replaceAll starts the pause too
    // and a second change inside it restarts it; a stale whole pass held
    // in flight is dropped or mapped.
    testWidgets('window then whole', (t) async {
      final raw = codeLines(3000);
      final c = testController(raw, language: 'go', syntax: recording);
      await pumpCode(t, c);
      await settleWork(t);
      expect(engineCalls.length, greaterThanOrEqualTo(2));
      expect(engineCalls.first.$1, lessThan(3000), reason: 'window first');
      expect(engineCalls[1].$1, 3000, reason: 'then the whole text');
      expect(c.debugSpansSettled, isTrue);

      engineCalls.clear();
      c.replaceAll('$raw\n// one more line');
      await t.pump(const Duration(milliseconds: 200));
      c.replaceAll('$raw\n// another line');
      await t.pump(const Duration(milliseconds: 200));
      testExecutor.flush();
      final beforePause = CoreStats.wholePassesStarted;
      await t.pump(const Duration(milliseconds: 60));
      testExecutor.flush();
      await t.pump();
      expect(CoreStats.wholePassesStarted, beforePause + 1);

      // A whole pass held in flight while the text moves on.
      c.replaceAll('$raw\n// third');
      await t.pump(const Duration(milliseconds: 250));
      expect(testExecutor.runOne(), isTrue);
      c.replaceAll('$raw\n// fourth');
      await settleWork(t);
      expect(c.debugSpansSettled, isTrue);
      final last = c.document.lineCount - 1;
      expect(highlightsOf(c).spansAt(last, 0), isNotNull);
      // No whole pass on the web.
    }, skip: kIsWeb);

    // B-HL-5: on the web no call gets more than 20,000 units (on the VM
    // the window is desktop's 200,000, and the engine's limit keeps the
    // whole pass of this 650,000-unit text from running).
    testWidgets('web steps capped', (t) async {
      final ticks = _Ticks();
      final c = CodeTextController(
        codeLines(40000),
        readOnly: true,
        language: 'go',
        syntax: recordingLimited,
        executor: SlicedExecutor(schedule: ticks.schedule),
      );
      addTearDown(c.dispose);
      await pumpCode(t, c);
      ticks.drain();
      await t.pump();
      ticks.drain();
      expect(engineCalls, isNotEmpty);
      for (final (_, units) in engineCalls) {
        expect(units, lessThanOrEqualTo(HighlightJob.windowUnits));
      }
      if (kIsWeb) expect(HighlightJob.windowUnits, 20000);
    });

    // B-HL-6: a 300,001-unit file is highlighted; with a limit of 200,000
    // only windows run, with none a whole pass too.
    testWidgets('no cap', (t) async {
      final raw = oneLine(300001).replaceAll(';', ';\n');
      final limited = testController(
        raw,
        language: 'go',
        syntax: recordingLimited,
      );
      await pumpCode(t, limited);
      await settleWork(t);
      expect(CoreStats.wholePassesStarted, 0);
      expect(highlightsOf(limited).spansAt(0, 0), isNotNull);
      // The web never runs a whole pass.
      if (kIsWeb) return;

      CoreStats.reset();
      final open = testController(raw, language: 'go', syntax: recording);
      await pumpCode(t, open);
      await settleWork(t);
      expect(CoreStats.wholePassesStarted, 1);
      final last = open.document.lineCount - 1;
      expect(highlightsOf(open).spansAt(last, 0), isNotNull);
    });

    // B-HL-10, K25: 10 versions of the first document, each served before
    // the next arrives, start at most 2 whole passes of it (the first
    // text's and the typing pause's); a second document's window is served
    // before the first's pending whole pass.
    testWidgets('passes coalesce', (t) async {
      final ticks = _Ticks();
      final shared = SlicedExecutor(schedule: ticks.schedule);
      final first = CodeTextController(
        codeLines(20000),
        readOnly: true,
        language: 'go',
        syntax: recording,
        executor: shared,
      );
      addTearDown(first.dispose);
      await pumpCode(t, first);
      final raw = first.document.text;
      // The first document's whole passes: the calls over all its lines.
      int wholesOfFirst() => engineCalls.where((c) => c.$1 > 20000).length;
      for (var v = 0; v < 10; v++) {
        first.replaceAll('$raw\n// version $v');
        await t.pump();
        ticks.drain();
        await t.pump();
      }
      expect(engineCalls, isNotEmpty);
      // The typing pause makes the first's whole pass due; it waits.
      await t.pump(const Duration(milliseconds: 300));
      final before = wholesOfFirst();
      final second = CodeTextController(
        codeLines(500),
        readOnly: true,
        language: 'go',
        syntax: recording,
        executor: shared,
      );
      addTearDown(second.dispose);
      await pumpCode(t, second);
      final served = engineCalls.length;
      ticks.drain();
      await t.pump();
      ticks.drain();
      expect(wholesOfFirst(), lessThanOrEqualTo(2));
      final calls = engineCalls.sublist(served);
      final windowOfSecond = calls.indexWhere((c) => c.$1 <= 500);
      final wholeOfFirst = calls.indexWhere((c) => c.$1 > 20000);
      expect(windowOfSecond, isNot(-1));
      if (kIsWeb) {
        expect(wholesOfFirst(), 0, reason: 'no whole pass on the web');
      } else {
        expect(before, 1, reason: "the first text's pass, then none");
        expect(wholeOfFirst, isNot(-1), reason: 'the pause runs one');
        expect(windowOfSecond, lessThan(wholeOfFirst));
      }
    });

    // B-HL-12 (S2 part): in a 2 MB line every call is within the window;
    // in a 150,000-unit line the whole pass takes it whole and the posted
    // chunk spans, joined, are that call's spans.
    testWidgets('long lines by chunk', (t) async {
      final huge = testController(
        oneLine(2000000),
        language: 'go',
        syntax: recordingLimited,
      );
      await pumpCode(t, huge, wrap: false);
      await settleWork(t);
      expect(engineCalls, isNotEmpty);
      for (final (_, units) in engineCalls) {
        expect(units, lessThanOrEqualTo(HighlightJob.windowUnits));
      }
      // The web never runs a whole pass.
      if (kIsWeb) return;

      engineCalls.clear();
      final line = oneLine(150000);
      final c = testController(line, language: 'go', syntax: recording);
      await pumpCode(t, c, wrap: false);
      await settleWork(t);
      expect(engineCalls.any((call) => call == (1, 150000)), isTrue);
      final chunks = c.document.lineChunks(0);
      var start = 0;
      for (var i = 0; i < chunks.length; i++) {
        final spans = highlightsOf(c).spansAt(0, i)!;
        expect(spans.toList(), [0, chunks[i].length, 1], reason: 'chunk $i');
        start += chunks[i].length;
      }
      expect(start, 150000);
    });

    // C.2 row 1.2c: once the whole pass has coloured the text, a window
    // for a new view leaves it alone, so a comment opened above the
    // window stays a comment.
    testWidgets('a window after the whole pass keeps its spans', (t) async {
      final raw = [
        '/* opens here',
        for (var i = 0; i < 3000; i++) 'inside $i',
        'ends */',
        'code after',
      ].join('\n');
      final c = testController(raw, language: 'go', syntax: _comments);
      await pumpCode(t, c);
      await settleWork(t);
      expect(highlightsOf(c).spansAt(2000, 0)?[2], 2);
      c.restore(const CodePlace(topLine: 2000));
      await t.pump();
      await settleWork(t);
      expect(c.debugSpansSettled, isTrue);
      expect(highlightsOf(c).spansAt(2000, 0)?[2], 2);
      expect(highlightsOf(c).spansAt(3002, 0)?[2], 1);
    }, skip: kIsWeb);
  });

  group('B-HL (S4)', () {
    // B-HL-11, K27: after one typed character outside any multi-line
    // construct, the next whole pass posts at most 2 lines.
    testWidgets('only changed lines posted', (t) async {
      // The web never runs a whole pass.
      if (kIsWeb) return;
      final c = await pumpEditable(
        t,
        codeLines(20000),
        language: 'go',
        syntax: recording,
      );
      await settleWork(t);
      await t.pump(const Duration(milliseconds: 250));
      await settleWork(t);
      expect(c.debugSpansSettled, isTrue);
      caretAt(c, c.document.lineEnd(10));
      await t.pump();
      final posted = CoreStats.spanLinesPosted;
      await typeText(t, 'x');
      await t.pump(const Duration(milliseconds: 250));
      await settleWork(t);
      expect(c.debugSpansSettled, isTrue);
      expect(CoreStats.spanLinesPosted - posted, lessThanOrEqualTo(2));
    });

    // B-HL-12 (S4 part): a keystroke in a 2 MB line remaps one chunk's
    // spans, looking at no more than the chunks the edit touched (never
    // every chunk of the line), and every later call stays within the
    // window. The caret is inside the window the view's hint gets (a long
    // line's first 200,000 units), so its chunk has spans to remap.
    testWidgets('a keystroke remaps one chunk', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final c = await pumpEditable(
        t,
        oneLine(2000000),
        caret: 100000,
        wrap: false,
        language: 'go',
        syntax: recordingLimited,
      );
      await settleWork(t);
      final chunks = c.document.lineChunks(0).length;
      final before = [
        for (var i = 0; i < chunks; i++) highlightsOf(c).spansAt(0, i),
      ];
      engineCalls.clear();
      final visited = CoreStats.spanChunksVisited;
      await typeText(t, 'x');
      expect(CoreStats.spanChunksVisited - visited, lessThanOrEqualTo(2));
      final edited = c.document.chunkAt(0, 100000);
      var changed = 0;
      for (var i = 0; i < chunks; i++) {
        if (!identical(highlightsOf(c).spansAt(0, i), before[i])) changed++;
      }
      expect(changed, lessThanOrEqualTo(1));
      expect(highlightsOf(c).spansAt(0, edited), isNotNull);
      await t.pump(const Duration(milliseconds: 250));
      await settleWork(t);
      for (final (_, units) in engineCalls) {
        expect(units, lessThanOrEqualTo(HighlightJob.windowUnits));
      }
    });
  });
}
