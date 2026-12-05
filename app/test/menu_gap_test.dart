import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/flutter_ui.dart';

import 'harness.dart';

// A menu hangs from its opener with room between them (reported
// 2026-12-02: "too close to the button"): Menu.gap under it, and the same
// over it when Flutter turns it upward or it opens above; a right-click's
// menu, which has no opener, opens at the pointer as before.

final List<MenuEntry> _entries = [
  for (final n in ['Repot', 'Water', 'Prune']) MenuEntry(n, onPick: () {}),
];

/// The open menu's panel: the smallest surface holding all its rows.
Rect _panel(WidgetTester tester) {
  final last = tester.getCenter(find.text('Prune'));
  final rects =
      [
          for (final e
              in find
                  .ancestor(
                    of: find.text('Repot'),
                    matching: find.byType(Material),
                  )
                  .evaluate())
            tester.getRect(find.byWidget(e.widget)),
        ].where((r) => r.contains(last)).toList()
        ..sort((a, b) => (a.width * a.height).compareTo(b.width * b.height));
  return rects.first;
}

Future<Rect> _open(
  WidgetTester tester,
  Alignment at, {
  bool above = false,
}) async {
  viewport(tester, const Size(600, 500));
  await tester.pumpWidget(
    themed(
      Align(
        alignment: at,
        child: Menu(
          entries: _entries,
          above: above,
          builder: (context, open) =>
              Button(label: 'Plants', onPressed: () => open()),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Plants'));
  await tester.pumpAndSettle();
  return tester.getRect(find.byType(Button));
}

void main() {
  testWidgets('under its opener, Menu.gap between them', (tester) async {
    final opener = await _open(tester, Alignment.topCenter);
    final menu = _panel(tester);
    expect(menu.top - opener.bottom, closeTo(Menu.gap, 0.01));
  });

  testWidgets('one that would run off the window under its opener is turned '
      'over it, the same gap kept', (tester) async {
    final opener = await _open(tester, Alignment.bottomCenter);
    final menu = _panel(tester);
    expect(menu.bottom, lessThanOrEqualTo(opener.top));
    expect(opener.top - menu.bottom, closeTo(Menu.gap, 0.01));
    expect(menu.top, greaterThanOrEqualTo(0));
  });

  testWidgets('an above menu keeps the same gap over its opener', (
    tester,
  ) async {
    final opener = await _open(tester, Alignment.center, above: true);
    final menu = _panel(tester);
    expect(opener.top - menu.bottom, closeTo(Menu.gap, 0.01));
  });

  testWidgets("a right-click's menu opens at the pointer, with no gap", (
    tester,
  ) async {
    viewport(tester, const Size(600, 500));
    await tester.pumpWidget(
      themed(
        Center(
          child: Menu(
            entries: _entries,
            builder: (context, open) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onSecondaryTapUp: (d) => open(d.localPosition),
              child: const SizedBox(key: Key('pot'), width: 200, height: 100),
            ),
          ),
        ),
      ),
    );
    final at = tester.getCenter(find.byKey(const Key('pot')));
    await tester.tapAt(at, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(_panel(tester).top, closeTo(at.dy, 0.01));
  });
}
