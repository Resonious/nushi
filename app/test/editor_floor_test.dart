import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/transcript_find.dart' show FindBar;
import 'package:nushi/editor/editor_find.dart';
import 'package:nushi/editor/editor_floor.dart';
import 'package:nushi/flutter_ui.dart' show EditableText;
import 'package:nushi/settings/settings.dart' show scrollPastEnd;
import 'package:re_editor/re_editor.dart';

import 'file_edit_helpers.dart';
import 'harness.dart';

// The file editor's scroll never goes above its start: below zero,
// re_editor's layout calls itself until the stack overflows, at every
// frame (the window froze and the text went undrawn). Without the floor
// the first pump here throws "Stack Overflow".
void main() {
  testWidgets('an offset below zero is refused, however it is asked: the '
      'editor lays out and keeps its text', (tester) async {
    final text = List.generate(48, (i) => 'ENV KEY_$i=value_$i').join('\n');
    final (d, _) = await openEditor(
      tester,
      {'notes.txt': utf8.encode(text)},
      open: const ['notes.txt'],
    );
    await press(tester, LogicalKeyboardKey.keyF, cmd: true);
    await tester.pump();
    final down = tester.widget<EditorFindBar>(find.byType(EditorFindBar)).down;
    final before = flooredAsks;
    down.jumpTo(-5);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(down.position.pixels, 0);
    down.position.correctBy(-9);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(down.position.pixels, 0);
    down.position.correctPixels(-3);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(down.position.pixels, 0);
    expect(flooredAsks - before, 3);
    expect(editOf(d, 'notes.txt').controller.codeLines.length, 48);
    await endEditor(tester, d);
  }, variant: onMacReEditor);

  // How it was met (as reported): with Scroll past end on, a short
  // file can scroll, and re_editor's own find, bringing a match to the
  // middle of the view, jumped to a place above the file's start. Its
  // find is never given a pattern now (ADR 0152) and Nushi's reveal keeps
  // to the scroll's range: this fails if either ever changes.
  testWidgets("a find in a short file with Scroll past end on: re_editor's "
      'find is never given a pattern, nothing asks for an offset above the '
      'start, and the editor lays out', (tester) async {
    scrollPastEnd.value = true;
    final text = [
      'FROM golang:1.25 AS build',
      'ARG VERSION=dev',
      for (var i = 0; i < 45; i++) 'ENV KEY_$i=value_$i',
      'CMD ["serve"]',
      '',
    ].join('\n');
    final (d, _) = await openEditor(
      tester,
      {'Dockerfile': utf8.encode(text)},
      open: const ['Dockerfile'],
    );
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyF, cmd: true);
    final bar = tester.widget<EditorFindBar>(find.byType(EditorFindBar));
    final marking = bar.find.marking;
    // Every pattern re_editor's find was given, in its value or its input.
    final given = <String>{};
    void record() => given
      ..add(marking.value?.option.pattern ?? '')
      ..add(marking.findInputController.text);
    marking.addListener(record);
    marking.findInputController.addListener(record);
    final field = find.descendant(
      of: find.byType(FindBar),
      matching: find.byType(EditableText),
    );
    final before = flooredAsks;
    Future<void> frames(String why) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull, reason: why);
      }
      expect(bar.down.position.pixels, greaterThanOrEqualTo(0), reason: why);
    }

    for (final query in ['a', 'ar', 'arg']) {
      await tester.enterText(field, query);
      await frames(query);
    }
    expect(bar.find.count, '1 of 1');
    // A query with many, stepped both ways, round the ends.
    await tester.enterText(field, 'e');
    await frames('e');
    for (final back in [false, true, true, false]) {
      if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await frames(back ? '⇧⏎' : '⏎');
    }
    marking
      ..removeListener(record)
      ..findInputController.removeListener(record);
    expect(given, {''}, reason: "re_editor's find was given a pattern");
    expect(flooredAsks - before, 0, reason: 'asked above the start');
    expect(editOf(d, 'Dockerfile').controller.codeLines.length, 49);
    await endEditor(tester, d);
  }, variant: onMacReEditor);
}
