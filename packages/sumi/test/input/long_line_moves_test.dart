import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/keys.dart';
import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

// Row moves on a long line (B.2.6, B.5.3, B.9.3): a chunk's rows count
// from the line's first row, not from the first chunk in view, and a
// move lays out only the chunk it lands in.
void main() {
  // B.5.3: a caret already in view needs no scroll, also in the middle of
  // a long wrapped line, where the chunks in view are not the first.
  testWidgets('a key in a long wrapped line keeps the view', (t) async {
    final c = testController(oneLine(100000));
    final focus = await pumpFocused(t, c);
    expect(focus.hasFocus, isTrue);
    verticalOf(t).jumpTo(17.0 * 400);
    await t.pump();
    final box = codeBox(t);
    await click(t, box.localToGlobal(const Offset(300, 500)));
    final before = verticalOf(t).pixels;
    await press(t, LogicalKeyboardKey.arrowRight);
    expect(verticalOf(t).pixels, before);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(verticalOf(t).pixels, before);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  // B.2.6: a move with the caret on a long line out of view shapes the
  // chunk it lands in, not the whole line.
  testWidgets('a key off screen shapes one chunk', (t) async {
    final c = testController('${oneLine(1 << 20)}\n${codeLines(400)}');
    await pumpFocused(t, c);
    caretAt(c, 10);
    await t.pump();
    verticalOf(t).jumpTo(verticalOf(t).maxScrollExtent);
    await t.pump();
    CodeTextStats.reset();
    CodeText.debugDeterministicCaret = true;
    await press(t, LogicalKeyboardKey.arrowRight);
    expect(c.selection.primary.head, 11);
    // The caret's chunk, and the view's rows when it scrolls there.
    expect(CodeTextStats.unitsShaped, lessThan(4 * 2048 + 1000 * 81));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  // B.9.3: ⌘→ on an unwrapped line goes to the line's end; ⌘← to its
  // start, also when scrolled sideways.
  testWidgets("⌘→ and ⌘← reach an unwrapped long line's ends", (t) async {
    final long = oneLine(99999);
    final c = testController('head\n$long\ntail');
    await pumpFocused(t, c, wrap: false);
    await click(t, globalAt(t, 1, 0));
    expect(c.selection.primary.head, 5);
    await press(t, LogicalKeyboardKey.arrowRight, meta: true);
    expect(c.selection.primary.head, 5 + long.length);
    await press(t, LogicalKeyboardKey.arrowLeft, meta: true);
    expect(c.selection.primary.head, 5);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  // B.9.3, B.6.2: Page Down moves the caret by the rows in view less one,
  // also inside a long wrapped line.
  testWidgets('Page Down in a long wrapped line moves a page', (t) async {
    final c = testController(oneLine(100000));
    await pumpFocused(t, c, size: const Size(600, 1020));
    verticalOf(t).jumpTo(17.0 * 400);
    await t.pump();
    final box = codeBox(t);
    await click(t, box.localToGlobal(const Offset(300, 950)));
    final rows = modelOf(c).rows;
    int rowOfCaret() {
      final head = c.selection.primary.head;
      final p = codeBox(t).rowsInView.pieces.firstWhere(
        (p) =>
            head >= p.layout.start && head <= p.layout.start + p.layout.length,
      );
      final rect = p.layout.caretRect(head, c.selection.primary.bias);
      return p.row + (rect.top / 17).round() - rows.rowOfLine(0);
    }

    final from = rowOfCaret();
    await press(t, LogicalKeyboardKey.pageDown);
    expect(rowOfCaret() - from, surfaceRows - 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
