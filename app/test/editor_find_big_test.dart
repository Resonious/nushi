import 'dart:convert';

import 'package:find/find.dart' show findCeiling;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/transcript_find.dart';
import 'package:nushi/editor/editor_find.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/settings/settings.dart';
import 'package:re_editor/re_editor.dart';

import 'big_sql.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';

// ⌘F in the editor on a file of long lines (a dump's extended inserts):
// re_editor paints each match it's given, every frame, at a cost that
// grows with its line's length, so it's given only those in sight (and a
// screen's worth around them), not the tens of thousands found. Past the
// 10,000 the find keeps, ⏎ and ⇧⏎ still reach every one.

/// A dump of a quarter of a megabyte: a few lines of tens of kilobytes.
final String _dump = bigSql(256 << 10, rows: 3000);

/// The same, in more lines (of about ten kilobytes): a screen holds one
/// or two of them, wrapped.
final String _longer = bigSql(256 << 10, rows: 300);

/// 12,000 numbered rows, "zq" once on each.
final String _rows = [
  for (var i = 0; i < 12000; i++) 'row ${'$i'.padLeft(5, '0')}: zq',
].join('\n');

/// Whether line [line] is laid out within the editor's view.
bool _shows(WidgetTester tester, int line) {
  final bar = tester.widget<EditorFindBar>(find.byType(EditorFindBar));
  final view = bar.down.position.viewportDimension;
  return bar.lines.value!.paragraphs.any(
    (p) => p.index == line && p.top >= 0 && p.bottom <= view,
  );
}

/// [q]'s matches in [_dump], case aside.
int _count(String q) => q.allMatches(_dump.toLowerCase()).length;

/// What re_editor was last given to paint.
List<CodeLineSelection> _painted(WidgetTester tester) =>
    tester.widget<EditorFindBar>(find.byType(EditorFindBar)).find.painted;

Future<EditorFind> _look(WidgetTester tester, String q) async {
  final f = tester.widget<EditorFindBar>(find.byType(EditorFindBar)).find;
  await tester.enterText(
    find.descendant(
      of: find.byType(FindBar),
      matching: find.byType(EditableText),
    ),
    q,
  );
  await tester.pumpAndSettle();
  expect(f.looking, isFalse);
  return f;
}

void main() {
  testWidgets('re_editor paints the matches in sight, not every one found; '
      'the count is the first 10,000 and more', (tester) async {
    final (d, _) = await openEditor(
      tester,
      {'dump.sql': utf8.encode(_dump)},
      open: const ['dump.sql'],
    );
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    editOf(d, 'dump.sql').controller.selection =
        const CodeLineSelection.collapsed(index: 0, offset: 0);
    await press(tester, LogicalKeyboardKey.keyF, cmd: true);
    final f = await _look(tester, 's');
    // Past the 10,000 kept, as the read-only source says it.
    expect(_count('s'), greaterThan(10000));
    expect(f.count, '1 of 10,000+');
    final painted = _painted(tester);
    expect(painted, isNotEmpty);
    expect(painted.length, lessThan(3000));
    // Every match on the lines in sight, as far as they show, is there:
    // the first line's are all in sight, but for the current one, which
    // shows as the selection.
    final first = [
      for (final m in painted)
        if (m.startIndex == 0) m,
    ];
    final line = _dump.split('\n').first.toLowerCase();
    expect(first, hasLength('s'.allMatches(line).length - 1));
    await endEditor(tester, d);
  }, variant: onMacReEditor);

  testWidgets('scrolled to the end, the matches there are painted', (
    tester,
  ) async {
    final (d, _) = await openEditor(
      tester,
      {'dump.sql': utf8.encode(_longer)},
      open: const ['dump.sql'],
    );
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyF, cmd: true);
    await _look(tester, 'settled');
    final down = tester
        .widget<Scrollable>(
          find
              .descendant(
                of: find.byType(CodeEditor),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .controller!;
    // re_editor's extent grows as it lays the long lines out: to the end
    // once it stops growing.
    for (var was = -1.0; down.position.maxScrollExtent != was;) {
      was = down.position.maxScrollExtent;
      down.jumpTo(was);
      await tester.pumpAndSettle();
    }
    // The last line with a match, a long one, at the end of the view.
    final last = _longer
        .split('\n')
        .lastIndexWhere((l) => l.toLowerCase().contains('settled'));
    final painted = _painted(tester);
    expect(painted.where((m) => m.startIndex == last), isNotEmpty);
    expect(painted.length, lessThan(3000));
    await endEditor(tester, d);
  }, variant: onMacReEditor);

  testWidgets("a long wrapped line's matches are painted half a screen "
      'past what shows, above and below, every one in sight', (tester) async {
    wrapLines.value = true;
    const unit = "('settled', 'see the earlier entry', 'select', 42), ";
    final line = 'INSERT INTO t VALUES ${unit * ((256 << 10) ~/ unit.length)}';
    final (d, _) = await openEditor(
      tester,
      {'one.sql': utf8.encode('$line\nend\n')},
      open: const ['one.sql'],
    );
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyF, cmd: true);
    final f = await _look(tester, 's');
    // Into the line, a screen or two from its top.
    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(CodeEditor), const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    final shows = f.sight.inSight.cut[0]!;
    final inSight = [
      for (final m in 's'.allMatches(line.toLowerCase()))
        if (m.start >= shows.start && m.end <= shows.end) m.start,
    ];
    expect(inSight.length, greaterThan(20));
    final painted = {
      for (final m in _painted(tester))
        if (m.startIndex == 0) m.startOffset,
    };
    // All in sight but the current one, which shows as the selection.
    expect(inSight.where((at) => !painted.contains(at)).length, lessThan(2));
    // A screen of them, and half a screen's more above and below.
    expect(painted.length, lessThan(inSight.length * 2.5));
    await endEditor(tester, d);
  }, variant: onMacReEditor);

  testWidgets('⏎ goes on past the 10,000 matches kept; ⇧⏎ from the first '
      "goes to the file's last, ⏎ from there round to the first", (
    tester,
  ) async {
    final (d, _) = await openEditor(
      tester,
      {'rows.txt': utf8.encode(_rows)},
      open: const ['rows.txt'],
    );
    final e = editOf(d, 'rows.txt');
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    e.controller.selection = const CodeLineSelection.collapsed(
      index: 0,
      offset: 0,
    );
    await press(tester, LogicalKeyboardKey.keyF, cmd: true);
    final f = await _look(tester, 'zq');
    expect(f.count, '1 of 10,000+');
    (int, int) selected() =>
        (e.controller.selection.startIndex, e.controller.selection.startOffset);
    // From the first, 9,999 steps to the 10,000th, the last kept.
    for (var i = 1; i < findCeiling; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    }
    await tester.pumpAndSettle();
    expect(f.count, '10000 of 10,000+');
    expect(selected(), (9999, 11));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(f.count, '10001 of 12000');
    expect(selected(), (10000, 11));
    expect(_shows(tester, 10000), isTrue);
    // Back to the first, and round the other way.
    e.controller.selection = const CodeLineSelection.collapsed(
      index: 0,
      offset: 0,
    );
    await _look(tester, 'z');
    await _look(tester, 'zq');
    expect(f.count, '1 of 10,000+');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(f.count, '12000 of 12000');
    expect(selected(), (11999, 11));
    expect(_shows(tester, 11999), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(f.count, '1 of 10,000+');
    expect(selected(), (0, 11));
    expect(_shows(tester, 0), isTrue);
    await endEditor(tester, d);
  }, variant: onMacReEditor);
}
