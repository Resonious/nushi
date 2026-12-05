import 'dart:convert';

import 'package:find/find.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/editor/editor_find.dart';
import 'package:nushi/editor/editor_haystack.dart';
import 'package:re_editor/re_editor.dart';

import 'file_edit_helpers.dart';
import 'harness.dart';

// ⌘F in the editor on 300,000 lines and past 10,000 matches (ADR 0152):
// what a key, a frame, a step and an edit cost, counted, never timed. A
// key looks at a slice at most, the count may come later, a frame paints
// the matches in sight, a step repaints the two it moves between and lays
// out nothing beyond the selection's own and the reveal's scroll.

/// 300,000 short lines, each with an s, every 40th a "sel": 7,500 of
/// those, under the editor's 1 MiB.
final String _text = [
  for (var i = 0; i < _lines; i++)
    if (i % 40 == 0) 'sel${i % 10}' else 's${i % 10}',
].join('\n');

const _path = 'lines.txt';

/// How many lines [_text] has.
const _lines = 300000;

/// The most lines a key looks at in a text of one-character lines: a
/// slice's worth, each line charged its character and [segmentCharge],
/// and the one that goes past it.
const int _oneCharLines = sliceChars ~/ (1 + segmentCharge) + 1;

EditorFindBar _bar(WidgetTester tester) =>
    tester.widget<EditorFindBar>(find.byType(EditorFindBar));

/// The editor on [_text], its caret at the start, and its bar open.
Future<EditorFind> _open(WidgetTester tester, Daemon d) async {
  await tester.tap(find.byType(CodeEditor));
  await tester.pump();
  editOf(d, _path).controller.selection = const CodeLineSelection.collapsed(
    index: 0,
    offset: 0,
  );
  await press(tester, LogicalKeyboardKey.keyF, cmd: true);
  await tester.pump();
  return _bar(tester).find;
}

/// Frames a millisecond apart, the test's clock, until the count is in.
Future<void> _counted(WidgetTester tester, EditorFind f) async {
  for (var i = 0; f.looking; i++) {
    if (i == 100) fail('not counted in 100 frames');
    await tester.pump(const Duration(milliseconds: 1));
  }
}

/// How many times the editor laid its lines out, from now.
int Function() _layouts(WidgetTester tester) {
  var n = 0;
  final lines = _bar(tester).lines;
  var seen = lines.value;
  void laidOut() {
    if (identical(lines.value, seen)) return; // scrolled sideways
    seen = lines.value;
    n++;
  }

  lines.addListener(laidOut);
  addTearDown(() => lines.removeListener(laidOut));
  return () => n;
}

/// The selection, as (line, start, end).
(int, int, int) _selected(WidgetTester tester) {
  final s = _bar(tester).find.editor.selection;
  return (s.startIndex, s.startOffset, s.endOffset);
}

/// Whether line [line] is laid out within the view.
bool _inView(WidgetTester tester, int line) {
  final bar = _bar(tester);
  final view = bar.down.position.viewportDimension;
  return bar.lines.value!.paragraphs.any(
    (p) => p.index == line && p.top >= 0 && p.bottom <= view,
  );
}

void main() {
  testWidgets('a key looks at a slice at most and the count comes after; '
      'the lines are read once, in turn, through one table', (tester) async {
    final (d, _) = await openEditor(
      tester,
      {_path: utf8.encode(_text)},
      open: const [_path],
    );
    final f = await _open(tester, d);
    Search.looked = 0;
    EditorHaystack.tables = 0;
    EditorHaystack.halvings = 0;
    tester.testTextInput.enterText('sel');
    expect(Search.looked, lessThanOrEqualTo(sliceChars + 4 + segmentCharge));
    expect(f.looking, isTrue);
    expect(f.count, '', reason: 'no count before the first');
    await _counted(tester, f);
    expect(f.count, '1 of 7500');
    // Every line once, charged as a line: nothing read twice.
    expect(Search.looked, _text.length - _lines + 1 + _lines * segmentCharge);
    await tester.pumpAndSettle();
    expect(EditorHaystack.tables, 1, reason: 'the text never changed');
    // In turn, a segment after another; by halves only for what's painted.
    expect(EditorHaystack.halvings, lessThan(10));
    // Typed on, to none: the last count till the answer, never "None"
    // before it.
    Search.looked = 0;
    tester.testTextInput.enterText('selq');
    expect(Search.looked, lessThanOrEqualTo(sliceChars + 4 + segmentCharge));
    expect(f.count, '1 of 7500', reason: "the last query's, till it's in");
    await _counted(tester, f);
    expect(f.count, 'None');
    // Past the ceiling: the key's slice, then the 10,000 and more after
    // it, the search stopping there.
    Search.looked = 0;
    tester.testTextInput.enterText('s');
    expect(Search.looked, lessThanOrEqualTo(sliceChars + 4 + segmentCharge));
    await _counted(tester, f);
    expect(f.count, '1 of 10,000+');
    expect(Search.looked, lessThan(10002 * (4 + segmentCharge)));
    await endEditor(tester, d);
  }, variant: onMacReEditor);

  testWidgets('a frame paints the matches in sight; a step repaints the two '
      'it moves between, and lays out only for the selection', (tester) async {
    final (d, _) = await openEditor(
      tester,
      {_path: utf8.encode(_text)},
      open: const [_path],
    );
    final f = await _open(tester, d);
    tester.testTextInput.enterText('s');
    await _counted(tester, f);
    await tester.pumpAndSettle();
    expect(f.count, '1 of 10,000+');
    expect(_selected(tester), (0, 0, 1));
    final laid = _bar(tester).lines.value!.paragraphs.length;
    final before = f.painted.toSet();
    // A line's s each, in sight and a screen's worth either way, but the
    // current one.
    expect(before, isNotEmpty);
    expect(before.length, lessThanOrEqualTo(3 * laid));
    final layouts = _layouts(tester);
    final down = _bar(tester).down;
    final at = down.position.pixels;
    Search.looked = 0;
    EditorHaystack.tables = 0;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(f.count, '2 of 10,000+');
    expect(_selected(tester), (1, 0, 1));
    expect(Search.looked, 0, reason: 'a step looks for nothing');
    expect(EditorHaystack.tables, 0);
    final after = f.painted.toSet();
    const old = CodeLineSelection(
      baseIndex: 0,
      baseOffset: 0,
      extentIndex: 0,
      extentOffset: 1,
    );
    const now = CodeLineSelection(
      baseIndex: 1,
      baseOffset: 0,
      extentIndex: 1,
      extentOffset: 1,
    );
    expect(after.difference(before), {old});
    expect(before.difference(after), {now});
    expect(layouts(), 1, reason: "the selection's, and no scroll");
    expect(down.position.pixels, at);
    await endEditor(tester, d);
  }, variant: onMacReEditor);

  testWidgets('a step to a match far out of sight jumps near it by the line '
      'height, then onto it once laid out', (tester) async {
    final (d, _) = await openEditor(
      tester,
      {_path: utf8.encode(_text)},
      open: const [_path],
    );
    final f = await _open(tester, d);
    tester.testTextInput.enterText('sel');
    await _counted(tester, f);
    await tester.pumpAndSettle();
    final layouts = _layouts(tester);
    Search.looked = 0;
    // ⇧⏎ from the first: the last, at the file's end.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(f.count, '7500 of 7500');
    expect(_selected(tester), (299960, 0, 3));
    expect(_inView(tester, 299960), isTrue);
    expect(Search.looked, 0);
    // The selection's layout, the jump's and at most a correction's.
    expect(layouts(), lessThanOrEqualTo(3));
    await endEditor(tester, d);
  }, variant: onMacReEditor);

  testWidgets('an edit while the bar is open looks again only from the '
      'segment it changed; the matches before it stand', (tester) async {
    final (d, _) = await openEditor(
      tester,
      {_path: utf8.encode(_text)},
      open: const [_path],
    );
    final f = await _open(tester, d);
    tester.testTextInput.enterText('sel');
    await _counted(tester, f);
    expect(f.count, '1 of 7500');
    final e = editOf(d, _path)
      ..controller.selection = const CodeLineSelection.collapsed(
        index: 299990,
        offset: 2,
      );
    Search.looked = 0;
    await typeIn(tester, e, '\nsel');
    await _counted(tester, f);
    expect(f.hits, hasLength(7501));
    // The segment of 256 lines the edit is in, and those after it: the
    // last 300,000 % 256 lines, and a line more.
    expect(Search.looked, lessThan(300 * (5 + segmentCharge)));
    expect(f.hits.last, '299991:0');
    // Typing in the editor neither moves the selection nor the view.
    expect(_selected(tester), (299991, 3, 3));
    await endEditor(tester, d);
  }, variant: onMacReEditor);

  testWidgets('in 300,000 lines of one character, a key looks at a '
      "slice's worth of lines, not a slice's worth of characters", (
    tester,
  ) async {
    final text = List.filled(_lines, 'k').join('\n');
    final (d, _) = await openEditor(
      tester,
      {_path: utf8.encode(text)},
      open: const [_path],
    );
    final f = await _open(tester, d);
    Search.looked = 0;
    tester.testTextInput.enterText('zq');
    expect(
      Search.looked ~/ (1 + segmentCharge),
      lessThanOrEqualTo(_oneCharLines),
    );
    expect(Search.looked, greaterThan(0));
    expect(f.looking, isTrue);
    await _counted(tester, f);
    expect(f.count, 'None');
    await endEditor(tester, d);
  }, variant: onMacReEditor);
}
