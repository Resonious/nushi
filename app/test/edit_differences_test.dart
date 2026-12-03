import 'dart:convert';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon.dart';
import 'package:nushi/file_edit.dart';
import 'package:nushi/settings.dart' show newCodeEditor;
import 'package:re_editor/re_editor.dart' show DefaultCodeLineNumber;

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'shown_source.dart' show codeColumn;

// The known differences of the new editor from re_editor (spec C.4.5, the
// S4 rows), each run on both engines with each engine's side asserted: a
// difference that was not planned, or one that went away, fails here.

/// The app with [text] as [path] in the editor, focused, the caret at
/// [column] of [line].
Future<(Daemon, FileEdit)> _editing(
  WidgetTester tester,
  String text, {
  String path = 'notes.txt',
  int line = 0,
  int column = 0,
}) async {
  final (d, _) = await openEditor(
    tester,
    {path: utf8.encode(text)},
    open: [path],
  );
  await tapEditor(tester);
  final e = editOf(d, path);
  placeCaret(e, line, column);
  await tester.pump();
  return (d, e);
}

void main() {
  setUpAll(loadFonts);

  // FX8: sumi's editor scales with the app's text size; re_editor drew
  // with no scaling.
  testWidgets('the editor scales with the text size', (tester) async {
    final (d, _) = await openEditor(tester, {'main.go': utf8.encode(goSource)});
    double row() => onNewEngine
        ? sumiController(tester).globalRectOfLines(0, 0)!.height
        : tester
              .widget<DefaultCodeLineNumber>(find.byType(DefaultCodeLineNumber))
              .notifier
              .value!
              .paragraphs
              .first
              .height;
    final before = row();
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(row() / before, closeTo(onNewEngine ? 1.5 : 1, 0.1));
    await endEditor(tester, d);
  }, variant: onMacEngines);

  // Decision 11 (C9): a merge from disk keeps the undo steps it does not
  // touch on sumi's engine; re_editor's history goes.
  testWidgets('a merge keeps the undo steps it does not touch', (tester) async {
    final (d, fake) = await openEditor(tester, {
      'main.go': utf8.encode(goSource),
    });
    final e = editOf(d);
    placeCaret(e, 0, 0);
    await typeIn(tester, e, '// top\n');
    fake.putFile('main.go', utf8.encode('$goSource// end\n'));
    await tester.pumpAndSettle();
    expect(e.text, '// top\n$goSource// end\n');
    expect(find.text('Merged a change from disk'), findsOneWidget);
    expect(e.buffer.canUndo, onNewEngine);
    if (onNewEngine) {
      e.code!.undo();
      await tester.pump();
      expect(e.text, '$goSource// end\n');
    }
    await endEditor(tester, d);
  }, variant: onMacEngines);

  // A.7.1, T7: Return and a one-caret Tab join the typing undo group, as
  // a Mac text field's "Undo Typing" does.
  testWidgets('Return and Tab join the typing undo step', (tester) async {
    final (d, e) = await _editing(tester, 'a\n', column: 1);
    await typeIn(tester, e, 'b');
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.tab);
    await typeIn(tester, e, 'c');
    expect(e.text, 'ab\n    c\n');
    await press(tester, LogicalKeyboardKey.keyZ, cmd: true);
    // One ⌘Z takes the whole typing back on sumi's engine; re_editor's
    // takes the last text typed only.
    expect(e.text, onNewEngine ? 'a\n' : 'ab\n    \n');
    await endEditor(tester, d);
  }, variant: onMacEngines);

  // C-D8: no auto-close, so Backspace between a pair deletes one
  // character on sumi's engine; re_editor deleted both.
  testWidgets('Backspace between a pair', (tester) async {
    final (d, e) = await _editing(tester, 'f()\n', column: 2);
    await press(tester, LogicalKeyboardKey.backspace);
    expect(e.text, onNewEngine ? 'f)\n' : 'f\n');
    await endEditor(tester, d);
  }, variant: onMacEngines);

  // Delete forward in leading spaces deletes one character on sumi's
  // engine, as a Mac field and JetBrains do.
  testWidgets('Delete forward in leading spaces', (tester) async {
    final (d, e) = await _editing(
      tester,
      'def f():\n    x\n',
      path: 'brew.py',
      line: 1,
    );
    await press(tester, LogicalKeyboardKey.delete);
    // re_editor deleted the indent unit.
    expect(e.text, onNewEngine ? 'def f():\n   x\n' : 'def f():\nx\n');
    await endEditor(tester, d);
  }, variant: onMacEngines);

  // B-D20: on the Mac a click while composing commits the composition
  // and moves the caret. Only sumi's side: a test has no input method to
  // commit re_editor's marked text, so its side would be the test's own.
  testWidgets('a click while composing commits and moves (macOS)', (
    tester,
  ) async {
    newCodeEditor.value = true;
    final (d, e) = await _editing(tester, 'one\ntwo\nthree\n');
    await composeIn(tester, e, 'に');
    expect(e.buffer.isComposing, isTrue);
    final c = sumiController(tester);
    final three = c.globalRectOfLines(2, 2)!;
    await tester.tapAt(
      three.centerLeft + Offset(codeColumn(tester) * 2, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(e.buffer.isComposing, isFalse);
    expect(e.text, 'にone\ntwo\nthree\n');
    expect(caretOf(e), (2, 2));
    await endEditor(tester, d);
  }, variant: onMac);
}
