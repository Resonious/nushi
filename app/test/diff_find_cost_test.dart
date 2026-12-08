import 'package:diff_view/diff_view.dart';
import 'package:find/find.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/changes_find.dart';
import 'package:nushi/changes/diff_box.dart';
import 'package:nushi/changes/diff_find.dart';
import 'package:nushi/editor/syntax.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';

import 'big_sql.dart';
import 'harness.dart';

// ⌘F in a diff of 1 MiB a side with tens of thousands of hits (issue
// 130, ADR 0152): what a key, a frame and a step cost, counted, never
// timed. A key looks at a slice at most and the count comes after it;
// a frame draws only the lines in sight; a step looks at nothing and
// draws again the two lines it moves between; ⏎ past the 10,000 kept
// still reaches every hit, in the order the whole walk had them.

/// A dump's diff, its notes changed on many lines: `s` is on most of them.
FileChange _change() {
  final old = bigSql(1000 << 10);
  return FileChange(
    path: 'dump.sql',
    oldText: old,
    newText: old.replaceAll('released early', 'Released Late'),
  );
}

/// The box on [change] with [f], its diff in (computed off the UI thread).
Future<DiffViewController> _boxed(
  WidgetTester tester,
  FileChange change,
  ChangesFind f, {
  Key? key,
}) async {
  await tester.pumpWidget(
    themed(DiffBox(change, key: key, fit: false, find: f)),
  );
  await untilReal(
    tester,
    () => find.byType(SideBySideDiff).evaluate().isNotEmpty,
  );
  return tester.widget<SideBySideDiff>(find.byType(SideBySideDiff)).controller;
}

/// Every hit of [query] in [c]'s lines, in the find's order, read whole.
List<String> _keys(DiffViewController c, String query) {
  final doc = c.document;
  final haystack = DiffHaystack(
    c.lines.lineAt,
    doc.oldLineCount,
    doc.newLineCount,
  );
  final q = Query(query);
  return [
    for (var i = 0; i < haystack.length; i++)
      for (final (start, end) in q.hitsIn(haystack.textOf(i)))
        hitKey(haystack.hit(i, start, end)),
  ];
}

/// What a whole search of [c]'s lines looks at: each segment's text and
/// its charge, once.
int _whole(DiffViewController c) {
  final doc = c.document;
  final haystack = DiffHaystack(
    c.lines.lineAt,
    doc.oldLineCount,
    doc.newLineCount,
  );
  var n = 0;
  for (var i = 0; i < haystack.length; i++) {
    n += haystack.textOf(i).length + segmentCharge;
  }
  return n;
}

/// The longest line of [change]: a slice can go past its characters by
/// one segment.
int _longest(FileChange change) => [
  ...change.oldText.split('\n'),
  ...change.newText.split('\n'),
].fold(0, (n, l) => l.length > n ? l.length : n);

/// Frames a millisecond apart, the test's clock, until [f]'s hits are in.
Future<void> _counted(WidgetTester tester, ChangesFind f) async {
  for (var i = 0; f.looking; i++) {
    if (i == 100) fail('not counted in 100 frames');
    await tester.pump(const Duration(milliseconds: 1));
  }
}

void main() {
  testWidgets('a key looks at a slice at most and the count comes after; a '
      'frame draws the lines in sight, a step two', (tester) async {
    final change = _change();
    final f = ChangesFind();
    addTearDown(f.dispose);
    final c = await _boxed(tester, change, f);
    final all = _keys(c, 's');
    expect(all.length, greaterThan(2 * findCeiling));
    f.open();
    await tester.pump();
    Search.looked = 0;
    SyntaxLines.linesMarked = 0;
    f.query = 's';
    expect(
      Search.looked,
      lessThanOrEqualTo(sliceChars + _longest(change) + segmentCharge),
      reason: "the key's own slice",
    );
    expect(f.looking, isTrue);
    expect(f.count, '', reason: 'no count before the first');
    expect(SyntaxLines.linesMarked, 0, reason: 'nothing drawn in the key');
    await _counted(tester, f);
    expect(f.count, '1 of 10,000+');
    expect(f.hits, all.take(findCeiling).toList());
    expect(f.current, all.first);
    // Drawn: the lines in sight, both panes, never every line with a hit.
    await tester.pump();
    final rows = (600 / c.resources.lineHeight).ceil() + 2;
    expect(SyntaxLines.linesMarked, inInclusiveRange(1, 2 * rows));
    // A step looks at nothing and draws the two lines it moved between.
    Search.looked = 0;
    SyntaxLines.linesMarked = 0;
    f.step(1);
    await tester.pump();
    expect(Search.looked, 0);
    expect(SyntaxLines.linesMarked, lessThanOrEqualTo(2));
    expect(f.current, all[1]);
  });

  testWidgets('a query under the ceiling reads each line once, and is '
      'counted whole', (tester) async {
    final change = _change();
    final f = ChangesFind();
    addTearDown(f.dispose);
    final c = await _boxed(tester, change, f);
    final all = _keys(c, 'released l');
    expect(all, isNotEmpty);
    expect(all.length, lessThan(findCeiling));
    f.open();
    Search.looked = 0;
    f.query = 'released l';
    expect(f.looking, isTrue, reason: 'more than one slice');
    await _counted(tester, f);
    expect(Search.looked, _whole(c), reason: 'nothing read twice');
    expect(f.count, '1 of ${all.length}');
    expect(f.hits, all);
  });

  testWidgets('⏎ past the 10,000 kept goes on to the next, ⇧⏎ before the '
      'first to the last of all, in the order of every hit', (tester) async {
    final change = _change();
    final f = ChangesFind();
    addTearDown(f.dispose);
    final c = await _boxed(tester, change, f);
    final all = _keys(c, 's');
    f
      ..open()
      ..query = 's';
    await _counted(tester, f);
    f.step(findCeiling - 1);
    expect(f.current, all[findCeiling - 1]);
    f.step(1);
    await _counted(tester, f);
    expect(f.current, all[findCeiling]);
    expect(f.count, startsWith('${findCeiling + 1} of '));
    f.step(-1);
    await _counted(tester, f);
    expect(f.current, all[findCeiling - 1]);
    // Back to the top, then round to the end.
    f.query = '';
    await tester.pump();
    f.query = 's';
    await _counted(tester, f);
    expect(f.current, all.first);
    f.step(-1);
    await _counted(tester, f);
    expect(f.current, all.last);
    expect(f.count, '${all.length} of ${all.length}');
    f.step(1);
    await _counted(tester, f);
    expect(f.current, all.first);
  });

  testWidgets('in a list of files, ⏎ and ⇧⏎ load the next 10,000 or the '
      'last; only the first and last hit of all go on to another file', (
    tester,
  ) async {
    final change = _change();
    final f = ChangesFind();
    addTearDown(f.dispose);
    final c = await _boxed(tester, change, f);
    final all = _keys(c, 's');
    final rolled = <int>[];
    f
      ..files = (1, 2)
      ..roll = rolled.add
      ..open()
      ..query = 's';
    await _counted(tester, f);
    f
      ..step(findCeiling - 1)
      ..step(1); // ⏎ on hit 10,000
    await _counted(tester, f);
    expect(rolled, isEmpty);
    expect(f.current, all[findCeiling]);
    f.step(-1); // ⇧⏎ on hit 10,001, the first of its batch
    await _counted(tester, f);
    expect(rolled, isEmpty);
    expect(f.current, all[findCeiling - 1]);
    f.step(1 - findCeiling);
    expect(f.current, all.first);
    f.step(-1); // ⇧⏎ on the first of all
    expect(rolled, [-1]);
    // To the last of all, round from the first with one file listed.
    f
      ..files = (1, 1)
      ..step(-1);
    await _counted(tester, f);
    expect(f.current, all.last);
    f
      ..files = (1, 2)
      ..step(-1); // ⇧⏎ on the last of all stays in the file
    expect(rolled, [-1]);
    f
      ..step(1)
      ..step(1); // ⏎ on the last of all
    expect(rolled, [-1, 1]);
  });

  testWidgets('a search a box left unfinished ends when the next file has no '
      'diff: ⏎ goes on to the file after it', (tester) async {
    final f = ChangesFind();
    addTearDown(f.dispose);
    await _boxed(tester, _change(), f, key: const ValueKey('big'));
    final rolled = <int>[];
    f
      ..files = (1, 2)
      ..roll = rolled.add
      ..open()
      ..query = 's';
    expect(f.looking, isTrue);
    final long = FileChange(
      path: 'long.txt',
      oldText: 'line\n' * (maxDiffLines + 1),
      newText: 'new line\n' * (maxDiffLines + 1),
    );
    await tester.pumpWidget(
      themed(DiffBox(long, key: const ValueKey('long'), fit: false, find: f)),
    );
    await tester.pump();
    expect(f.looking, isFalse);
    expect(f.hits, isEmpty);
    f.step(1);
    expect(rolled, [1]);
    await tester.pump(const Duration(milliseconds: 1)); // the slice dropped
  });

  testWidgets('a file come to from the one after it starts at its last hit '
      'of all', (tester) async {
    final change = _change();
    final f = ChangesFind();
    addTearDown(f.dispose);
    await _boxed(
      tester,
      FileChange(path: 'a.txt', oldText: 'x\n', newText: 's\n'),
      f,
    );
    f
      ..open()
      ..query = 's';
    await tester.pump();
    expect(f.count, '1 of 1');
    f.arrive(-1);
    final c = await _boxed(tester, change, f, key: const ValueKey('next'));
    await _counted(tester, f);
    final all = _keys(c, 's');
    expect(f.current, all.last);
    expect(f.count, '${all.length} of ${all.length}');
  });

  testWidgets('a box made while the bar is open starts its search after '
      'the frame, not in its build', (tester) async {
    final f = ChangesFind();
    addTearDown(f.dispose);
    f
      ..open()
      ..query = 'line';
    final change = FileChange(
      path: 'a.txt',
      oldText: 'a line\nkept line\n',
      newText: 'the line\nkept line\nnew line\n',
    );
    int? inBuild;
    Search.looked = 0;
    await tester.pumpWidget(
      themed(
        Column(
          children: [
            Expanded(child: DiffBox(change, fit: false, find: f)),
            // Built after the box: what the box's build looked at.
            Builder(
              builder: (_) {
                inBuild = Search.looked;
                return const SizedBox();
              },
            ),
          ],
        ),
      ),
    );
    expect(inBuild, 0);
    expect(Search.looked, greaterThan(0), reason: 'after the frame');
    await tester.pump();
    expect(f.count, '1 of 4');
  });
}
