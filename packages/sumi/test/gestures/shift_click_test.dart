import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-MOUSE-4', () {
    // Shift-click: Linux and Windows keep the anchor; macOS expands from
    // the nearer end (Flutter's macOS rule).
    testWidgets('per platform', (t) async {
      final c = testController('alpha beta gamma delta epsilon');
      await pumpCode(t, c);
      final start = c.document.lineStart(0);
      c.selection = CodeSelection.single(SelectionRange(start + 6, start + 16));
      await t.pump();
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await click(t, globalAt(t, 0, 2));
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      final r = c.selection.primary;
      // Nearer to the start: the far end stays, the range grows left.
      expect((r.anchor, r.head), (start + 16, start + 2));
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('per platform (Linux)', (t) async {
      final c = testController('alpha beta gamma delta epsilon');
      await pumpCode(t, c);
      c.selection = const CodeSelection.single(SelectionRange(6, 16));
      await t.pump();
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await click(t, globalAt(t, 0, 2));
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      final r = c.selection.primary;
      expect((r.anchor, r.head), (6, 2));
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  }, skip: 'lane (c)');
}
