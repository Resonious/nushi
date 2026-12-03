import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

SemanticsNode _node(WidgetTester t) => codeBox(t).debugSemantics!;

void main() {
  group('B-A11Y', () {
    // B-A11Y-1: a multiline text field whose value is the caret line, the
    // selection inside it, read-only following the controller.
    testWidgets('text field node', (t) async {
      final handle = t.ensureSemantics();
      final c = testController('first line\nsecond line here\nthird');
      await pumpFocused(t, c);
      c.selection = CodeSelection.single(
        SelectionRange(
          c.document.lineStart(1) + 2,
          c.document.lineStart(1) + 6,
        ),
      );
      await t.pump();
      expect(
        _node(t),
        isSemantics(
          isTextField: true,
          isMultiline: true,
          isReadOnly: true,
          isFocused: true,
          value: 'second line here',
          textDirection: TextDirection.ltr,
        ),
      );
      final data = _node(t).getSemanticsData();
      expect(
        data.textSelection,
        const TextSelection(baseOffset: 2, extentOffset: 6),
      );
      // The web is read-only only (decision 4).
      if (!kIsWeb) {
        c.readOnly = false;
        await t.pump();
        expect(_node(t), isSemantics(isReadOnly: false));
      }
      handle.dispose();
    });

    // B-A11Y-2: never more than 4,096 units, even on a 2 MB line.
    testWidgets('bounded value', (t) async {
      final handle = t.ensureSemantics();
      final c = testController(oneLine(2000000));
      await pumpFocused(t, c, wrap: false);
      caretAt(c, 1000000);
      await t.pump();
      final value = _node(t).getSemanticsData().value;
      expect(value.length, lessThanOrEqualTo(4096));
      expect(value, isNotEmpty);
      handle.dispose();
    });
  });

  group('B.10 actions', () {
    // Moves by character and word, and a set selection mapped from the
    // window to the document, work in read-only mode.
    testWidgets('move and select', (t) async {
      final handle = t.ensureSemantics();
      final c = testController('zero\nalpha beta\ngamma');
      await pumpFocused(t, c);
      final start = c.document.lineStart(1);
      caretAt(c, start);
      await t.pump();
      final owner = codeBox(t).owner!.semanticsOwner!;
      final id = _node(t).id;
      owner.performAction(
        id,
        SemanticsAction.moveCursorForwardByCharacter,
        false,
      );
      expect(c.selection.primary.head, start + 1);
      owner.performAction(id, SemanticsAction.moveCursorForwardByWord, true);
      expect(c.selection.primary.range, CodeRange(start + 1, start + 5));
      owner.performAction(id, SemanticsAction.setSelection, {
        'base': 6,
        'extent': 10,
      });
      expect(c.selection.primary.range, CodeRange(start + 6, start + 10));
      expect(c.document.text, 'zero\nalpha beta\ngamma');
      handle.dispose();
    });
  });

  group('B-A11Y', () {
    // B-A11Y-5's S2 stand-in until imeWindow lands (S4's lane (a) deletes
    // it): a selection across lines shows the caret line, the selection
    // clipped to it.
    testWidgets('selection across lines shows the caret line', (t) async {
      final handle = t.ensureSemantics();
      final c = testController('zero\nalpha\nbeta\ngamma\ndelta');
      await pumpFocused(t, c);
      final d = c.document;
      c.selection = CodeSelection.single(
        SelectionRange(d.lineStart(1) + 1, d.lineStart(3) + 2),
      );
      await t.pump();
      final data = _node(t).getSemanticsData();
      expect(data.value, 'gamma');
      expect(
        data.textSelection,
        const TextSelection(baseOffset: 0, extentOffset: 2),
      );
      handle.dispose();
    });
  });

  group('B-A11Y', () {
    // B-A11Y-5: a selection across three short lines is in the value
    // whole (the window of A.4's imeWindow, which S4's lane (a) builds).
    testWidgets('selection across lines is in the value', (t) async {
      final handle = t.ensureSemantics();
      final c = testController('zero\nalpha\nbeta\ngamma\ndelta');
      await pumpFocused(t, c);
      final d = c.document;
      c.selection = CodeSelection.single(
        SelectionRange(d.lineStart(1) + 1, d.lineStart(3) + 2),
      );
      await t.pump();
      final data = _node(t).getSemanticsData();
      expect(data.value, 'alpha\nbeta\ngamma');
      expect(
        data.textSelection,
        const TextSelection(baseOffset: 1, extentOffset: 13),
      );
      handle.dispose();
    });
  }, skip: 'lane (a)');

  group('B-A11Y-1 (editable)', () {
    // Editable: not read-only, the value is the input client's window (the
    // same string and offsets), and cut and paste join the actions.
    testWidgets('text field node, editable', (t) async {
      // The web is read-only only (decision 4).
      if (kIsWeb) return;
      final handle = t.ensureSemantics();
      final c = testController('first\nsecond line\nthird', readOnly: false);
      await pumpFocused(t, c);
      caretAt(c, c.document.lineStart(1) + 3);
      await t.pump();
      final data = _node(t).getSemanticsData();
      expect(_node(t), isSemantics(isTextField: true, isReadOnly: false));
      expect(data.value, 'second line');
      expect(data.textSelection, const TextSelection.collapsed(offset: 3));
      expect(data.hasAction(SemanticsAction.cut), isTrue);
      expect(data.hasAction(SemanticsAction.paste), isTrue);
      expect(data.hasAction(SemanticsAction.setText), isFalse);
      c.readOnly = true;
      await t.pump();
      final readOnly = _node(t).getSemanticsData();
      expect(readOnly.hasAction(SemanticsAction.cut), isFalse);
      expect(readOnly.hasAction(SemanticsAction.paste), isFalse);
      handle.dispose();
    });
  }, skip: 'lane (a)');
}
