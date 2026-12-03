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
      c.readOnly = false;
      await t.pump();
      expect(_node(t), isSemantics(isReadOnly: false));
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

    // B-A11Y-5: a selection across three short lines is in the value
    // whole (the window of A.4's imeWindow, which lane (j) of S1 builds).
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
  }, skip: 'lane (c)');
}
