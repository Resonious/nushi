import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/tab_indent.dart';
import 'package:re_editor/re_editor.dart';

import 'fake_daemon.dart' show loadFonts;
import 'file_edit_helpers.dart';
import 'harness.dart';

// Tab, ⇧Tab and Return's indent: re_editor's functions on their own
// (`tab_indent.dart`, which goes with re_editor), then the same cases
// typed into the editor under both engines (spec C.4.6).

CodeLineEditingValue _value(String text, CodeLineSelection s) =>
    CodeLineEditingValue(codeLines: CodeLines.fromText(text), selection: s);

String _text(CodeLineEditingValue v) => v.codeLines.asString(TextLineBreak.lf);

void main() {
  test('which files indent with tabs', () {
    expect(indentsWithTabs('Makefile', ''), isTrue);
    expect(indentsWithTabs('a/b/rules.mk', ''), isTrue);
    expect(indentsWithTabs('main.go', '  spaces\n'), isTrue);
    expect(indentsWithTabs('a.c', '\tx\n\ty\n  z\n'), isTrue);
    expect(indentsWithTabs('a.c', '\tx\n  y\n  z\n'), isFalse);
    expect(indentsWithTabs('a.txt', 'plain\n'), isFalse);
  });

  test('Tab and ⇧Tab over lines move each by a tab, the selection with '
      'them', () {
    const text = 'a\n\tb\nc\n';
    final indented = tabIndent(
      _value(
        text,
        const CodeLineSelection(
          baseIndex: 0,
          baseOffset: 0,
          extentIndex: 2,
          extentOffset: 0,
        ),
      ),
    );
    // The last line, reached only at its start, stays.
    expect(_text(indented), '\ta\n\t\tb\nc\n');
    expect(indented.selection.extentOffset, 0);
    final out = tabOutdent(indented);
    expect(_text(out), text);
    // Spaces go four at most.
    final spaces = tabOutdent(
      _value('      x', const CodeLineSelection.collapsed(index: 0, offset: 6)),
    );
    expect(_text(spaces), '  x');
    expect(spaces.selection.extentOffset, 2);
    // A tab's columns at most, whatever Tab size says.
    for (final (size, left) in [(2, '    x'), (8, 'x')]) {
      final v = tabOutdent(
        _value(
          '      x',
          const CodeLineSelection.collapsed(index: 0, offset: 6),
        ),
        size: size,
      );
      expect(_text(v), left, reason: '$size');
    }
  });

  test('Return carries the line’s tabs and spaces', () {
    final v = tabNewLine(
      _value('\t  x()', const CodeLineSelection.collapsed(index: 0, offset: 5)),
    );
    expect(_text(v), '\t  x(\n\t  \t\n\t  )');
    expect(v.selection.extent, const CodeLinePosition(index: 1, offset: 4));
  });

  group('in the editor', () {
    setUpAll(loadFonts);

    testWidgets('Tab and ⇧Tab over lines move each by a tab, the selection '
        'with them', (tester) async {
      const text = 'a\n\tb\nc\n';
      final (d, _) = await openEditor(
        tester,
        {'Makefile': utf8.encode(text)},
        open: const ['Makefile'],
      );
      final e = editOf(d, 'Makefile');
      await tapEditor(tester);
      placeCaret(e, 0, 0, toLine: 2, toColumn: 0);
      await tester.pump();
      await press(tester, LogicalKeyboardKey.tab);
      // The last line, reached only at its start, stays.
      expect(e.text, '\ta\n\t\tb\nc\n');
      expect(caretOf(e), (2, 0));
      await press(tester, LogicalKeyboardKey.tab, shift: true);
      expect(e.text, text);
      await endEditor(tester, d);
    }, variant: onMacEngines);

    testWidgets('in a tab-indented file ⇧Tab takes spaces a tab wide at '
        'most', (tester) async {
      final (d, _) = await openEditor(tester, {
        'main.go': utf8.encode('      x'),
      });
      final e = editOf(d);
      await tapEditor(tester);
      placeCaret(e, 0, 6);
      await tester.pump();
      await press(tester, LogicalKeyboardKey.tab, shift: true);
      expect(e.text, '  x');
      expect(caretOf(e), (0, 2));
      await endEditor(tester, d);
    }, variant: onMacEngines);

    testWidgets('Return carries the line’s tabs and spaces', (tester) async {
      final (d, _) = await openEditor(tester, {
        'main.go': utf8.encode('\t  x()'),
      });
      final e = editOf(d);
      await tapEditor(tester);
      placeCaret(e, 0, 5);
      await tester.pump();
      await press(tester, LogicalKeyboardKey.enter);
      expect(e.text, '\t  x(\n\t  \t\n\t  )');
      expect(caretOf(e), (1, 4));
      await endEditor(tester, d);
    }, variant: onMacEngines);
  });
}
