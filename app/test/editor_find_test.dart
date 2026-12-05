import 'dart:convert';

import 'package:find/find.dart' show sliceChars;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/transcript_find.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/editor/editor_find.dart';
import 'package:nushi/editor/later_find.dart' show LaterHits;
import 'package:nushi/editor/sumi_find.dart' show CodeFind;
import 'package:nushi/files/file_view.dart';
import 'package:nushi/files/files_pane.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/main.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/native/native.dart';
import 'package:nushi/native/window_drag_linux.dart';
import 'package:re_editor/re_editor.dart' show CodeEditor;
import 'package:sumi/sumi.dart' show CodeMark, CodeText, MarkRole, MarkSink;

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';

// ⌘F in the preview's editor (ADR 0096): it finds in the file while the
// focus is in it, the chat's find otherwise; ⏎ and ⇧⏎ step, Esc closes, and
// nothing typed in the bar edits the file or saves it.

/// A file with "print" five times, the first on its first line.
const _source =
    'package main // print, print\n'
    '\n'
    'func main() {\n'
    '\tprintln("hi")\n'
    '\tPrintln("there")\n'
    '\tfmt.Print(1)\n'
    '}\n';

Finder get _bar => find.byType(FindBar);

Finder get _field =>
    find.descendant(of: _bar, matching: find.byType(EditableText));

/// The bar's find, on either engine: re_editor's `EditorFind`, or the
/// code view's.
LaterHits _findOf(WidgetTester tester) =>
    tester.widget<FindBar>(_bar).find as LaterHits;

/// Whether the text starts below the bar, on either engine.
bool _roomAbove(WidgetTester tester) => onNewEngine
    ? (tester.state(editorView) as CodeFind).roomAbove.value
    : tester
          .widget<EditorFindBar>(find.byType(EditorFindBar))
          .find
          .roomAbove
          .value;

/// The matches marked as such, the current one not among them: on
/// re_editor's engine every match its find selects but the current
/// (none once it closes), on the code view's its hit marks.
int _othersMarked(WidgetTester tester) {
  if (!onNewEngine) {
    final f = tester
        .widget<CodeEditor>(find.byType(CodeEditor))
        .findController!;
    return f.value == null ? 0 : f.allMatchSelections!.length;
  }
  final view = tester.widget<CodeText>(editableCode);
  final sink = _Sink();
  for (var line = 0; line < view.controller.document.lineCount; line++) {
    for (final m in view.marks) {
      m.collect(line, 0, 1 << 20, sink);
    }
  }
  return sink.marks.where((m) => m.role == MarkRole.hit).length;
}

final class _Sink implements MarkSink {
  final marks = <CodeMark>[];

  @override
  void add(CodeMark mark) => marks.add(mark);
}

/// The editor focused, the caret at its start, then ⌘F.
Future<void> _openFind(WidgetTester tester, Daemon d) async {
  await tapEditor(tester);
  placeCaret(editOf(d), 0, 0);
  await tester.pump();
  await press(tester, LogicalKeyboardKey.keyF, cmd: true);
}

/// Types [q] in the bar, settled: the bar says [count]. The match comes
/// into view a frame or two after the key: those frames take no time on
/// the test's clock, as when re_editor's isolate answered between them,
/// so the bar's caret blinks as it did (the goldens').
Future<void> _look(WidgetTester tester, String q, String count) async {
  await tester.enterText(_field, q);
  await tester.pump();
  await tester.pump();
  await tester.pumpAndSettle();
  expect(find.text(count), findsOne);
}

/// The editor's selection, as (line, start, end).
(int, int, int) _selected(Daemon d) {
  final (:anchor, :head) = selectionOf(editOf(d));
  final (
    start,
    end,
  ) = anchor.$1 < head.$1 || anchor.$1 == head.$1 && anchor.$2 <= head.$2
      ? (anchor, head)
      : (head, anchor);
  return (start.$1, start.$2, end.$2);
}

Future<void> _shiftEnter(WidgetTester tester) async {
  await press(tester, LogicalKeyboardKey.enter, shift: true);
}

void main() {
  setUpAll(loadFonts);

  testWidgets('⌘F in the editor finds in the file; in the prompt box, the '
      'chat', (tester) async {
    final (d, _) = await openEditor(tester, {'main.go': utf8.encode(_source)});
    await _openFind(tester, d);
    expect(_bar, findsOne);
    expect(find.text('Find in the file'), findsOne);
    expect(
      find.descendant(of: find.byType(FilesPane), matching: _bar),
      findsOne,
    );
    expect(chatC(d).find.query, isNull);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'find');
    // ⌘F again, from the bar, stays there.
    await press(tester, LogicalKeyboardKey.keyF, cmd: true);
    expect(_bar, findsOne);
    expect(chatC(d).find.query, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_bar, findsNothing);
    expect(editorFocused, isTrue);
    // The prompt box: the chat's find, the file's stays shut.
    await tester.tap(find.byType(EditableText).first);
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.keyF, cmd: true);
    expect(chatC(d).find.query, '');
    expect(find.text('Find in the chat'), findsOne);
    expect(find.text('Find in the file'), findsNothing);
    await endEditor(tester, d);
  }, variant: onMacEngines);

  testWidgets('the count, ⏎ and ⇧⏎ through the matches (case aside) as the '
      'selection, round; Esc leaves the last selected', (tester) async {
    final (d, _) = await openEditor(tester, {'main.go': utf8.encode(_source)});
    await _openFind(tester, d);
    await _look(tester, 'print', '1 of 5');
    final f = _findOf(tester);
    expect(f.hits, ['0:16', '0:23', '3:1', '4:1', '5:5']);
    expect(_selected(d), (0, 16, 21));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('2 of 5'), findsOne);
    expect(_selected(d), (0, 23, 28));
    await _shiftEnter(tester);
    await _shiftEnter(tester);
    expect(find.text('5 of 5'), findsOne);
    expect(_selected(d), (5, 5, 10));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('1 of 5'), findsOne);
    // The selected match isn't tinted with the others.
    expect(_othersMarked(tester), 4);
    await _look(tester, 'nowhere', 'None');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_bar, findsNothing);
    expect(_selected(d), (0, 16, 21));
    expect(_othersMarked(tester), 0);
    await endEditor(tester, d);
  }, variant: onMacEngines);

  testWidgets('typing in the bar neither edits the file nor saves it; the '
      'editor edits as before once it closes', (tester) async {
    final (d, fake) = await openEditor(tester, {
      'main.go': utf8.encode(_source),
    });
    final e = editOf(d);
    await tapEditor(tester);
    placeCaret(e, 0, 0);
    await typeIn(tester, e, '// ');
    expect(e.unsaved, isTrue);
    await press(tester, LogicalKeyboardKey.keyF, cmd: true);
    await _look(tester, 'main', '1 of 2');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(e.text, '// $_source');
    expect(fake.writes, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(fake.writes, isEmpty);
    expect(editorFocused, isTrue);
    placeCaret(e, 0, 0);
    await typeIn(tester, e, 'x');
    expect(e.text, 'x// $_source');
    // The prompt box still saves.
    await tester.tap(find.byType(EditableText).first);
    await tester.pumpAndSettle();
    expect(utf8.decode(fake.writes.single.data), 'x// $_source');
    await endEditor(tester, d);
  }, variant: onMacEngines);

  testWidgets("× with the focus in the prompt box: the editor doesn't take "
      "it, and what is typed next doesn't edit the file", (tester) async {
    final (d, _) = await openEditor(tester, {'main.go': utf8.encode(_source)});
    await _openFind(tester, d);
    await _look(tester, 'print', '1 of 5');
    final prompt = find.byType(EditableText).first;
    await tester.tap(prompt);
    await tester.pumpAndSettle();
    await tester.enterText(prompt, 'half a prompt');
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      isNot(anyOf(editorLabel, 'find')),
    );
    // The click unfocuses the prompt box (a text field's tap outside, as on
    // any button) before × closes the bar.
    await tester.tap(
      find.descendant(of: _bar, matching: find.byIcon(Icons.close)),
    );
    await tester.pumpAndSettle();
    expect(_bar, findsNothing);
    expect(editorFocused, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.pumpAndSettle();
    expect(editOf(d).text, _source);
    await endEditor(tester, d);
  }, variant: onMacEngines);

  testWidgets('typed fast, the count never says "None" for a text with '
      'matches while the search looks', (tester) async {
    // More than a slice: the count comes after the keys, between frames.
    final big = '$_source${'// ${'x' * 60}\n' * 5000}';
    expect(big.length, greaterThan(sliceChars));
    final (d, _) = await openEditor(tester, {'main.go': utf8.encode(big)});
    await _openFind(tester, d);
    final f = _findOf(tester);
    final counts = <String>[];
    f.addListener(() => counts.add(f.count));
    // As the bar's field does, with no frame between the keys.
    for (final q in ['p', 'pr', 'pri', 'prin', 'print']) {
      f.query = q;
    }
    expect(f.looking, isTrue);
    expect(f.count, '');
    for (var i = 0; f.looking; i++) {
      expect(i, lessThan(20), reason: 'counted in a few frames');
      await tester.pump(const Duration(milliseconds: 1));
    }
    await tester.pumpAndSettle();
    expect(counts, isNot(contains('None')));
    expect(counts.last, '1 of 5');
    expect(f.hits, ['0:16', '0:23', '3:1', '4:1', '5:5']);
    // Typed on to a text with none: the last count till it's looked.
    counts.clear();
    f.query = 'printz';
    expect(f.looking, isTrue);
    expect(f.count, '1 of 5');
    await tester.pumpAndSettle();
    expect(counts.toSet(), {'1 of 5', 'None'});
    expect(f.count, 'None');
    await endEditor(tester, d);
  }, variant: onMacEngines);

  testWidgets('an edit while the bar is open is found again at once, and '
      'leaves the caret where it typed', (tester) async {
    final (d, _) = await openEditor(tester, {'main.go': utf8.encode(_source)});
    await _openFind(tester, d);
    await _look(tester, 'println', '1 of 2');
    final f = _findOf(tester);
    final e = editOf(d);
    placeCaret(e, 6, 1);
    await typeIn(tester, e, '\nprintln()');
    // The text's one segment looked at again, in the edit's own slice.
    expect(f.looking, isFalse);
    expect(f.hits, ['3:1', '4:1', '7:0']);
    expect(_selected(d), (7, 9, 9));
    await endEditor(tester, d);
  }, variant: onMacEngines);

  testWidgets('Control+F on Linux', (tester) async {
    native
      ..conventions = linuxConventions
      ..window = const LinuxWindow();
    final (d, _) = await openEditor(tester, {'main.go': utf8.encode(_source)});
    await tapEditor(tester);
    await press(tester, LogicalKeyboardKey.keyF, ctrl: true);
    expect(find.text('Find in the file'), findsOne);
    expect(chatC(d).find.query, isNull);
    await endEditor(tester, d);
  }, variant: onLinuxEngines);

  testWidgets('a match under the bar at the top: the text starts below it', (
    tester,
  ) async {
    // Wide enough for the Files pane's viewer at its 560, not narrowed
    // (ADR 0123): the match's column is under the bar.
    final (d, _) = await openEditor(tester, {
      'main.go': utf8.encode('${'x' * 120} needle\n$_source'),
    });
    await _openFind(tester, d);
    await _look(tester, 'needle', '1 of 1');
    expect(_roomAbove(tester), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_roomAbove(tester), isFalse);
    await endEditor(tester, d);
  }, variant: onMacEngines);

  for (final brightness in Brightness.values) {
    testWidgets('the bar over the file (${brightness.name})', (tester) async {
      final (d, _) = await openEditor(tester, {
        'main.go': utf8.encode(_source),
      }, brightness: brightness);
      await _openFind(tester, d);
      await _look(tester, 'print', '1 of 5');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await highlightedIn(tester, editOf(d));
      await tester.pumpAndSettle();
      // The new engine's image has a name of its own until re_editor
      // goes (spec C.4.6).
      final sumi = onNewEngine ? 'sumi_' : '';
      await expectLater(
        find.byType(FileView),
        matchesGoldenFile('goldens/editor_find_$sumi${brightness.name}.png'),
      );
      // The window, wide and narrow, to look at.
      for (final width in [1700.0, 720.0]) {
        viewport(tester, Size(width, 900), brightness: brightness);
        await tester.pumpAndSettle();
        final bar = tester.getRect(_bar);
        final pane = tester.getRect(find.byType(FileView));
        expect(bar.right, lessThanOrEqualTo(pane.right));
        expect(bar.left, greaterThanOrEqualTo(pane.left));
        expectTextInside(tester, width);
        await render(
          tester,
          find.byType(NushiApp),
          'editor_find_$sumi${width.toInt()}_${brightness.name}',
        );
      }
      await endEditor(tester, d);
    }, variant: onMacEngines);
  }
}
