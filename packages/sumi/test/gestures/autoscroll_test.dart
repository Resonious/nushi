import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/testing.dart';

import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-MOUSE-6', () {
    // A drag held 200 px below the view scrolls ceil(200 / lh) rows a
    // frame, at most V, on a ticker: counted in frames, never time.
    testWidgets('counted', (t) async {
      final c = testController(codeLines(3000));
      await pumpCode(t, c);
      final box = codeBox(t);
      final g = await t.startGesture(
        globalAt(t, 10, 2),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveTo(box.localToGlobal(Offset(200, testSurface.height + 200)));
      await t.pump();
      final start = verticalOf(t).pixels;
      const frames = 10;
      for (var i = 0; i < frames; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      final rows = (200 / 17).ceil().clamp(0, surfaceRows);
      expect(verticalOf(t).pixels - start, frames * rows * 17.0);
      await g.up();
      await t.pump();
      expect(c.selection.primary.isEmpty, isFalse);
    });
  }, skip: 'lane (c)');
}
