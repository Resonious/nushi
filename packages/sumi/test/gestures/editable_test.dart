import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/editing.dart';
import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

const _lines = ['alpha beta gamma', 'call(foo.bar)', '日本語の文章です', 'last line'];

void main() {
  // Inventory 2.7a and 2.7b in the editable view: a click places the
  // caret where typing goes, a drag and a shift-click select, a double
  // click selects the word rule's run and a triple click the line, the
  // same gestures as read-only (B-MOUSE-1 to 4), on a view that edits.
  group('B-MOUSE (editable)', () {
    testWidgets('click, drag, shift-click, double and triple click', (t) async {
      if (kIsWeb) return;
      final c = await pumpEditable(t, _lines.join('\n'));
      final d = c.document;

      await click(t, globalAt(t, 1, 5));
      expect(
        c.selection.primary.range,
        CodeRange.collapsed(d.lineStart(1) + 5),
      );
      await typeText(t, 'x');
      expect(c.document.lineText(1), 'call(xfoo.bar)');

      final g = await t.startGesture(
        globalAt(t, 0, 6),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveTo(globalAt(t, 0, 10));
      await t.pump();
      await g.up();
      await t.pump(const Duration(milliseconds: 500));
      expect(c.selection.primary.range, const CodeRange(6, 10));

      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await click(t, globalAt(t, 0, 16));
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump(const Duration(milliseconds: 500));
      expect(c.selection.primary.range, const CodeRange(6, 16));

      final word = c.document.lineStart(2) + 1;
      final expected = selectWordAt(
        modelOf(c).state,
        word,
      )!.selection.primary.range;
      await click(t, globalAt(t, 2, 1, dx: 1), count: 2);
      expect(c.selection.primary.range, expected);
      await t.pump(const Duration(milliseconds: 500));

      await click(t, globalAt(t, 3, 2), count: 3);
      final last = c.document.lineStart(3);
      expect(
        c.selection.primary.range,
        CodeRange(last, last + 'last line'.length),
      );
      await typeText(t, 'end');
      expect(c.document.lineText(3), 'end');
      expect(c.document.lineCount, 4);
    }, variant: macAndLinux);
  });
}
