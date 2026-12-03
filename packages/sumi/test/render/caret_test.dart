import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-PAINT-3', () {
    // K21: ten blinks re-record no content; only the caret changes.
    testWidgets('blink records only the caret', (t) async {
      CodeText.debugDeterministicCaret = false;
      final c = testController(codeLines(500));
      await pumpFocused(t, c);
      final box = codeBox(t);
      final records = CodeTextStats.contentRecords;
      final shown = <bool>[];
      for (var half = 0; half < 20; half++) {
        await t.pump(const Duration(milliseconds: 500));
        shown.add(box.caretBlink.value);
      }
      expect(CodeTextStats.contentRecords, records);
      expect(shown.where((s) => s).length, 10);
      expect(shown.where((s) => !s).length, 10);
      // Any caret move shows it at once and restarts the cycle.
      caretAt(c, 3);
      await t.pump();
      expect(box.caretBlink.value, isTrue);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('B-SEL', () {
    /// The caret's box in the box's coordinates.
    Rect caretBox(WidgetTester t, CodeTextController c) {
      final box = codeBox(t);
      final g = box.geometry!;
      final head = c.selection.primary.head;
      final line = c.document.lineAt(head);
      final column = head - c.document.lineStart(line);
      final p = box.rowsInView.pieces.lastWhere(
        (p) => p.line == line && column >= p.layout.start,
      );
      return p.layout
          .caretRect(column, c.selection.primary.bias)
          .translate(g.textLeft + p.left, p.top);
    }

    // B.6.2, B.5.3: the caret at the end of a line that fills the wrap
    // width shows inside the text area.
    testWidgets('a row end caret is inside the text area', (t) async {
      final c = testController('${'x' * 40}\nnext');
      final probe = testController('x');
      await pumpCode(t, probe);
      final narrow = codeBox(t).metrics!.narrowAdvance;
      final gutter = codeBox(t).geometry!.gutter.right;
      final focus = await pumpFocused(
        t,
        c,
        size: Size(gutter + 40 * narrow, 300),
      );
      expect(focus.hasFocus, isTrue);
      caretAt(c, 40);
      await t.pump();
      expect(
        caretBox(t, c).right,
        lessThanOrEqualTo(codeBox(t).geometry!.textArea.right),
      );
    });

    // B.5.3: unwrapped, ⌘→ on the widest line brings its end caret into
    // the text area with two columns to spare.
    testWidgets("the widest line's end shows unwrapped", (t) async {
      final c = testController('${'word ' * 400}end\nshort');
      await pumpFocused(t, c, wrap: false);
      caretAt(c, 0);
      await t.pump();
      await press(t, LogicalKeyboardKey.arrowRight, meta: true);
      final g = codeBox(t).geometry!;
      final narrow = codeBox(t).metrics!.narrowAdvance;
      final caret = caretBox(t, c);
      expect(caret.right, lessThanOrEqualTo(g.textArea.right));
      expect(caret.left, lessThanOrEqualTo(g.textArea.right - 2 * narrow));
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });
}
