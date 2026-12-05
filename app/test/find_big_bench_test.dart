import 'dart:convert';
import 'dart:io';

import 'package:find/find.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/editor_find.dart';
import 'package:nushi/editor/find_marks.dart';
import 'package:nushi/editor/later_find.dart';
import 'package:re_editor/re_editor.dart';

import 'big_sql.dart';
import 'fake_daemon.dart' show loadFonts;
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'preview_find_fixture.dart';
import 'shown_source.dart';

// Timings of ⌘F in large files, to read, not to check: what a key holds
// the UI thread for in a read-only source, in sumi's code view and in
// SourceView (5 MiB the most the Files pane shows; 20 MB beyond it), and
// in the editor (1 MiB the most), and a scroll with the matches marked.
// A debug build's times, a few times a release build's. It asserts
// nothing about time, and runs only with NUSHI_FIND_BENCH set:
//
//   NUSHI_FIND_BENCH=1 flutter test test/find_big_bench_test.dart

final bool _skip = !Platform.environment.containsKey('NUSHI_FIND_BENCH');

const _queries = ['s', 'se', 'sel', 'sele', 'selxq', ''];

String _ms(int micros) => (micros / 1000).toStringAsFixed(1);

/// Prints a line of the report.
// ignore: avoid_print
void _say(String line) => print(line);

/// 300,000 short lines, every 40th a "sel", no s on the others: under
/// the editor's 1 MiB.
String _shortLines() => [
  for (var i = 0; i < 300000; i++)
    if (i % 40 == 0) 'sel${i % 10}' else 'k${i % 10}',
].join('\n');

/// Until [done], for a count found in an isolate (on the real clock) or
/// in slices between frames (the test's): the real event loop a turn, a
/// frame of a millisecond, again; three minutes at most.
Future<void> _counted(WidgetTester tester, bool Function() done) async {
  final limit = Stopwatch()..start();
  while (!done()) {
    if (limit.elapsed > const Duration(minutes: 3)) fail('not counted');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 1));
  }
}

void main() {
  setUpAll(loadFonts);

  // (megabytes, rows an INSERT line): a dump's lines of 30 rows, a
  // migration's of one, and extended inserts of hundreds of kilobytes.
  for (final (mb, rows) in [(1, 30), (5, 30), (20, 30), (5, 1), (5, 5000)]) {
    testWidgets(
      'a read-only source, $mb MB, $rows rows a line',
      (tester) async {
        final text = bigSql(mb << 20, rows: rows);
        final (d, _) = await openEditor(
          tester,
          {'dump.sql': utf8.encode(text)},
          open: const [],
          readOnly: const {'dump.sql'},
        );
        final open = Stopwatch()..start();
        chatC(d).openInFiles('dump.sql');
        await tester.pumpAndSettle();
        _say(
          '$mb MB, ${'\n'.allMatches(text).length} lines, $rows rows a line: '
          'opened in ${_ms(open.elapsedMicroseconds)} ms',
        );
        await tester.tap(shownView, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        final view = codeTextReadOnly ? 'code view' : 'SourceView';
        _say('  in $view');
        await press(tester, LogicalKeyboardKey.keyF, cmd: true);
        await tester.pumpAndSettle();
        final lines = text.split('\n');
        final f = barFind(tester) as LaterFind;
        for (final q in _queries) {
          Search.looked = 0;
          final key = Stopwatch()..start();
          tester.testTextInput.enterText(q);
          final held = key.elapsedMicroseconds;
          final looked = Search.looked;
          while (f.looking) {
            await tester.pump(const Duration(milliseconds: 1));
          }
          final counted = key.elapsedMicroseconds;
          final frame = Stopwatch()..start();
          await tester.pump();
          // A slice alone: what each later turn holds the thread for.
          final slice = Stopwatch()..start();
          Search().start(
            codeTextReadOnly
                ? DocHaystack(shownController(tester).document)
                : LineHaystack(lines, cut: 5000),
            Query(q),
            done: (_) {},
          );
          _say(
            '  "$q": the key ${_ms(held)} ms (${looked ~/ 1024} KB looked '
            'at), a slice ${_ms(slice.elapsedMicroseconds)} ms, the whole '
            'search with its frames ${_ms(counted)} ms, a frame after '
            '${_ms(frame.elapsedMicroseconds)} ms; ${f.count}',
          );
          await tester.pumpAndSettle();
        }
        tester.testTextInput.enterText('se');
        await tester.pumpAndSettle();
        final scroll = Stopwatch()..start();
        for (var i = 0; i < 10; i++) {
          await tester.drag(shownView, const Offset(0, -400));
          await tester.pump();
        }
        _say('  scrolling: ${_ms(scroll.elapsedMicroseconds ~/ 10)} ms a drag');
        await endEditor(tester, d);
      },
      variant: macCodeViews,
      skip: _skip,
      timeout: const Timeout.factor(10),
    );
  }

  // (what, text): dumps of a megabyte or a quarter, and 300,000 short
  // lines (#130's count of 11.5 s), every 40th a "sel".
  for (final (what, textOf) in [
    ('1000 KB, 30 rows a line', () => bigSql(1000 << 10)),
    ('1000 KB, 1 row a line', () => bigSql(1000 << 10, rows: 1)),
    ('256 KB, 5000 rows a line', () => bigSql(256 << 10, rows: 5000)),
    ('1000 KB, 5000 rows a line', () => bigSql(1000 << 10, rows: 5000)),
    ('300,000 short lines', _shortLines),
  ]) {
    testWidgets(
      'the editor, $what',
      (tester) async {
        final text = textOf();
        final (d, _) = await openEditor(
          tester,
          {'dump.sql': utf8.encode(text)},
          open: const ['dump.sql'],
        );
        _say('editor, $what, ${'\n'.allMatches(text).length} lines');
        await tester.tap(find.byType(CodeEditor));
        await tester.pump();
        await press(tester, LogicalKeyboardKey.keyF, cmd: true);
        await tester.pumpAndSettle();
        final f = tester.widget<EditorFindBar>(find.byType(EditorFindBar)).find;
        for (final q in _queries) {
          final key = Stopwatch()..start();
          tester.testTextInput.enterText(q);
          final alone = key.elapsedMicroseconds;
          await tester.pump();
          final held = key.elapsedMicroseconds;
          await _counted(tester, () => !f.looking);
          final frame = Stopwatch()..start();
          await tester.pump();
          _say(
            '  "$q": the key ${_ms(alone)} ms, with its frame '
            '${_ms(held)} ms, counted after '
            '${_ms(key.elapsedMicroseconds)} ms, a frame then '
            '${_ms(frame.elapsedMicroseconds)} ms, ${f.painted.length} '
            'painted; ${f.count}',
          );
        }
        tester.testTextInput.enterText('s');
        await _counted(tester, () => !f.looking);
        final scroll = Stopwatch()..start();
        for (var i = 0; i < 10; i++) {
          await tester.drag(find.byType(CodeEditor), const Offset(0, -400));
          await tester.pump();
        }
        _say('  scrolling: ${_ms(scroll.elapsedMicroseconds ~/ 10)} ms a drag');
        await endEditor(tester, d);
      },
      variant: onMac,
      skip: _skip,
      timeout: const Timeout.factor(10),
    );
  }
}
