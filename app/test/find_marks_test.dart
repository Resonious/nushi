import 'dart:convert';

import 'package:find/find.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/transcript_find.dart' show FindBar;
import 'package:nushi/editor/find_marks.dart';
import 'package:nushi/editor/later_find.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart' show codeLines;

import 'fake_daemon.dart' show loadFonts;
import 'file_edit_helpers.dart';
import 'harness.dart';

/// What a view is given for one line.
final class _Sink implements MarkSink {
  final marks = <CodeMark>[];

  @override
  void add(CodeMark mark) => marks.add(mark);
}

/// A find over [doc] as a code view holds one: its search, its marks.
final class _Found {
  new(this.doc) {
    sliced = SlicedFind(find, key: (_, line, start) => '$line:$start');
    marks = FindMarks(sliced, () => doc);
  }

  CodeDocument doc;
  final find = LaterFind();
  late final SlicedFind sliced;
  late final FindMarks marks;

  /// [typed] in the bar, its search started (its first slice only).
  void type(String typed) {
    find
      ..open()
      ..query = typed;
    sliced.look(DocHaystack(doc), Query(typed));
  }

  List<CodeMark> on(int line, {int from = 0, int to = 1 << 20}) {
    final sink = _Sink();
    marks.collect(line, from, to, sink);
    return sink.marks;
  }

  void dispose() {
    sliced.cancel();
    marks.dispose();
    find.dispose();
  }
}

/// Frames until [f]'s search ends: a slice a frame, failing past 200.
Future<void> _counted(WidgetTester tester, LaterFind f) async {
  for (var i = 0; f.looking; i++) {
    if (i == 200) fail('not counted in 200 frames');
    await tester.pump(const Duration(milliseconds: 1));
  }
}

/// [n] lines of one character each.
String _oneCharLines(int n) => List.filled(n, 'a').join('\n');

void main() {
  setUpAll(loadFonts);

  setUp(() {
    DocHaystack.read = 0;
    FindMarks.comparisons = 0;
    Search.looked = 0;
  });

  test('a snapshot as the haystack: its lines, each charged as a line', () {
    final doc = CodeDocument.fromRaw('first line\r\nsecond\n\nlast');
    final h = DocHaystack(doc);
    expect(h.length, 4);
    expect(
      [for (var i = 0; i < 4; i++) h.textOf(i)],
      ['first line', 'second', '', 'last'],
    );
    expect(h.costOf(0), segmentCharge);
    expect(DocHaystack.read, 4);
  });

  testWidgets('the kept hits of a line in the columns asked, the current '
      'one marked current; none while the bar is shut', (tester) async {
    final f = _Found(
      CodeDocument.fromRaw('alpha beta alpha\nnone here\nALPHA end'),
    );
    addTearDown(f.dispose);
    expect(f.on(0), isEmpty, reason: 'no query yet');
    f.type('alpha');
    await _counted(tester, f.find);
    expect(f.find.count, '1 of 3');
    expect(f.on(0), [
      const CodeMark(0, 5, MarkRole.current),
      const CodeMark(11, 16, MarkRole.hit),
    ]);
    expect(f.on(1), isEmpty);
    expect(f.on(2), [const CodeMark(0, 5, MarkRole.hit)]);
    // Only what touches the columns in sight.
    expect(f.on(0, from: 8, to: 20), [const CodeMark(11, 16, MarkRole.hit)]);
    f.find.step(1);
    expect(f.on(0), [
      const CodeMark(0, 5, MarkRole.hit),
      const CodeMark(11, 16, MarkRole.current),
    ]);
    expect(f.marks.anyIn(1, 2, MarkRole.hit), isTrue);
    expect(f.marks.anyIn(1, 1, MarkRole.hit), isFalse);
    expect(f.marks.anyIn(0, 0, MarkRole.current), isTrue);
    expect(f.marks.anyIn(1, 2, MarkRole.current), isFalse);
    expect(f.marks.anyIn(0, 2, MarkRole.custom), isFalse);
    f.find.close();
    expect(f.on(0), isEmpty);
    expect(f.marks.anyIn(0, 2, MarkRole.hit), isFalse);
  });

  testWidgets('the view is told as the find changes', (tester) async {
    final f = _Found(CodeDocument.fromRaw('beta beta'));
    addTearDown(f.dispose);
    var told = 0;
    f.marks.addListener(() => told++);
    f.type('beta');
    await _counted(tester, f.find);
    expect(told, greaterThan(0));
    told = 0;
    f.find.step(1);
    expect(told, 1);
  });

  testWidgets('while a new query is looked for, a line finds its own with '
      "it, not the last query's hits", (tester) async {
    final f = _Found(CodeDocument.fromRaw(codeLines(30000)));
    addTearDown(f.dispose);
    f.type('alpha');
    await _counted(tester, f.find);
    f.type(':= 2 +');
    expect(f.find.looking, isTrue);
    expect(f.doc.lineText(0), contains('alpha'));
    expect(f.on(0), isEmpty, reason: "the last query's hits aren't shown");
    final line = f.on(2);
    expect(f.doc.lineText(2), contains(':= 2 +'));
    expect(line, hasLength(1));
    expect(
      f.doc.lineText(2).substring(line.single.start, line.single.end),
      ':= 2 +',
    );
    await _counted(tester, f.find);
    expect(f.find.looking, isFalse);
    expect(f.on(2), hasLength(1));
  });

  testWidgets('K11: a line finds its hits among the 10,000 kept in 14 '
      'comparisons at most; one past them finds its own', (tester) async {
    final f = _Found(CodeDocument.fromRaw(codeLines(300000)));
    addTearDown(f.dispose);
    f.type(':=');
    await _counted(tester, f.find);
    expect(f.find.count, '1 of 10,000+');
    final kept = f.sliced.hits;
    expect(kept.length, findCeiling);
    final last = kept.segment(kept.length - 1);
    for (final line in [0, 1, 5000, last - 1, last]) {
      FindMarks.comparisons = 0;
      final marks = f.on(line);
      expect(FindMarks.comparisons, lessThanOrEqualTo(14), reason: '$line');
      final text = f.doc.lineText(line);
      expect(marks.length, ':='.allMatches(text).length, reason: '$line');
    }
    // Far past the 10,000th: in sight, it shows its own.
    const far = 299990;
    final text = f.doc.lineText(far);
    expect(text, contains(':='));
    final own = f.on(far);
    expect(own, [
      CodeMark(text.indexOf(':='), text.indexOf(':=') + 2, MarkRole.hit),
    ]);
  });

  testWidgets('K16: a key looks at one slice, reading at most '
      'sliceChars / segmentCharge lines, in code and in one-character '
      'lines', (tester) async {
    for (final text in [codeLines(300000), _oneCharLines(300000)]) {
      final f = _Found(CodeDocument.fromRaw(text));
      DocHaystack.read = 0;
      Search.looked = 0;
      f.type('zz');
      // The key's own slice, before any frame.
      expect(DocHaystack.read, lessThanOrEqualTo(sliceChars ~/ segmentCharge));
      expect(Search.looked, lessThanOrEqualTo(sliceChars + segmentCharge + 64));
      expect(f.find.looking, isTrue);
      await _counted(tester, f.find);
      expect(f.find.count, 'None');
      expect(DocHaystack.read, f.doc.lineCount, reason: 'each line once');
      f.dispose();
    }
  });

  testWidgets('K16: a re-read while the bar is open looks again from its '
      'first changed line, the hits above it kept', (tester) async {
    final raw = codeLines(300000);
    final c = CodeTextController(raw, readOnly: true);
    addTearDown(c.dispose);
    final f = _Found(c.document);
    addTearDown(f.dispose);
    f.type('func gamma');
    await _counted(tester, f.find);
    final before = f.find.hits.length;
    expect(before, greaterThan(1000));
    expect(before, lessThan(findCeiling));
    // The disk changes one line near the end: a func line goes.
    final lines = raw.split('\n');
    final at = lines.lastIndexWhere((l) => l.contains('func gamma'));
    lines[at] = lines[at].replaceFirst('func gamma', 'func zeta');
    c.replaceAll(lines.join('\n'));
    final update = c.updates.value!;
    expect(update.firstLine, at);
    DocHaystack.read = 0;
    f
      ..doc = c.document
      ..sliced.refresh(DocHaystack(c.document), from: update.firstLine);
    await _counted(tester, f.find);
    expect(DocHaystack.read, c.document.lineCount - at);
    expect(f.find.hits.length, before - 1);
  });

  // K16 in the editor (editor_find_cost_test's bound on the new engine):
  // a line typed near the end of 300,000 lines while the bar is open.
  testWidgets('K16: an edit typed in the editor looks again from its line, '
      'the hits above it kept, the selection where it typed', (tester) async {
    // 300,000 short lines under the editor's 1 MiB, every 40th a "sel".
    final text = [
      for (var i = 0; i < 300000; i++)
        if (i % 40 == 0) 'sel${i % 10}' else 's${i % 10}',
    ].join('\n');
    final (d, _) = await openSumiEditor(
      tester,
      {'lines.txt': utf8.encode(text)},
      open: const ['lines.txt'],
    );
    final e = editOf(d, 'lines.txt');
    await tapEditor(tester);
    placeCaret(e, 0, 0);
    await press(tester, LogicalKeyboardKey.keyF, cmd: true);
    final f = tester.widget<FindBar>(find.byType(FindBar)).find as LaterFind;
    tester.testTextInput.enterText('sel');
    await _counted(tester, f);
    expect(f.count, '1 of 7500');
    placeCaret(e, 299990, 0);
    DocHaystack.read = 0;
    await typeIn(tester, e, 'sel');
    await _counted(tester, f);
    expect(f.hits, hasLength(7501));
    expect(f.hits.last, '299990:0');
    // From the edit's line to the end, each line once.
    expect(DocHaystack.read, 300000 - 299990);
    expect(selectionOf(e), (anchor: (299990, 3), head: (299990, 3)));
    await endEditor(tester, d);
  }, variant: onMac);
}
