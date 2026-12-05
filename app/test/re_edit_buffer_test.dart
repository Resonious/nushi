import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/re_edit_buffer.dart';
import 'package:re_editor/re_editor.dart';
import 'package:sumi/core.dart' show IndentUnit;

// Today's editing engine behind the seam (spec C.1.6): clean by text,
// every change from disk keeps the cursor's line and column and clears
// undo, as FileEdit did before.

ReEditBuffer _buffer(String text) {
  final b = ReEditBuffer(
    CodeLineEditingController.fromText(text),
    saved: text,
    indentBy: const IndentUnit.tabs(),
  );
  addTearDown(b.dispose);
  return b;
}

void main() {
  test('clean is the saved text, and flips', () {
    final b = _buffer('a\nb');
    final flips = <bool>[];
    b.clean.addListener(() => flips.add(b.isClean));
    expect(b.isClean, isTrue);
    b.controller.replaceSelection('x');
    expect(b.isClean, isFalse);
    final written = b.text;
    b.markSaved(written);
    expect(b.isClean, isTrue);
    expect(written.sameRaw('xa\nb'), isTrue);
    expect(written.rawLines(), ['xa\n', 'b']);
    expect(written.rawChunks().join(), 'xa\nb');
    expect(flips, [false, true]);
    expect(b.perLineEndings, isFalse);
  });

  test('a change from disk keeps the caret and clears undo', () {
    final b = _buffer('one\ntwo\nthree');
    b.controller.selection = const CodeLineSelection.collapsed(
      index: 1,
      offset: 2,
    );
    b.controller.replaceSelection('X');
    expect(b.canUndo, isTrue);
    b.replaceAll('one\ntwX\nthree\nfour');
    expect(b.controller.selection.extentIndex, 1);
    expect(b.controller.selection.extentOffset, 3);
    expect(b.canUndo, isFalse);
    b.applyExternal([
      (fromLine: 0, toLine: 1, rawLines: ['zero\n', 'ONE\n']),
    ]);
    expect(b.text.rawChunks().join(), 'zero\nONE\ntwX\nthree\nfour');
    expect(b.canUndo, isFalse);
    expect(b.indent, const IndentUnit.tabs());
    b.readOnly = true;
    expect(b.readOnly, isTrue);
  });
}
