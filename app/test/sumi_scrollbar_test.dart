import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/sumi_view.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/theme.dart' show MacScrollbar;
import 'package:sumi/sumi.dart';

import 'harness.dart';

// B-SCROLL-12 (spec O11): the app's MacScrollbar over sumi's own vertical
// Scrollable shows as the mouse comes near the right edge and drags the
// view, as it does over a list.

/// [n] lines of invented code.
String _lines(int n) =>
    [for (var i = 0; i < n; i++) 'value_$i := compute($i) + offset'].join('\n');

void main() {
  testWidgets("the Mac's scrollbar over the code view shows near the edge "
      'and its thumb drags the view', (tester) async {
    viewport(tester, const Size(800, 600));
    await tester.pumpWidget(
      themed(CodeTextView(_lines(3000), path: '/work/sample/values.go')),
    );
    await tester.pump(); // the scrollbar's painter has the view's size
    final bar = find.byType(MacScrollbar);
    expect(bar, findsOne);
    expect(
      find.descendant(of: find.byType(CodeText), matching: bar),
      findsOne,
      reason: "sumi builds the app's bar through its scrollbarBuilder",
    );
    final down = tester.widget<MacScrollbar>(bar).controller!;
    expect(down.position.axis, Axis.vertical);
    expect(down.position.maxScrollExtent, greaterThan(17 * 2000));
    final painter =
        tester
                .widgetList<CustomPaint>(
                  find.descendant(of: bar, matching: find.byType(CustomPaint)),
                )
                .first
                .foregroundPainter!
            as ScrollbarPainter;
    final right = tester.getRect(bar).right;
    final top = tester.getRect(bar).top;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset(right - 200, top + 300));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(Offset(right - 6, top + 12));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(painter.fadeoutOpacityAnimation.value, 1);
    await mouse.down(Offset(right - 6, top + 6));
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await mouse.moveBy(const Offset(0, 50));
      await tester.pump();
    }
    await mouse.up();
    await tester.pumpAndSettle();
    final p = down.position;
    // A quarter or so of the track's length: about as far down the text.
    expect(p.pixels, greaterThan(p.maxScrollExtent / 8));
    expect(p.pixels, lessThan(p.maxScrollExtent / 2));
  }, variant: onMac);
}
