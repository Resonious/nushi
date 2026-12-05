import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/plain_tabs.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';

const _labels = [(0, 'Chat'), (1, 'Changes 12'), (2, 'Pull request')];

Widget _themed(Widget child) => themed(Center(child: child));

PlainTabs<int> _tabs(ValueChanged<int> onChanged, {bool fill = false}) =>
    PlainTabs(value: 0, tabs: _labels, onChanged: onChanged, fill: fill);

/// The focus ring's box on the tab labelled [label], if it's drawn.
Decoration? _ring(WidgetTester tester, String label) => tester
    .widget<Container>(
      find
          .ancestor(of: find.text(label), matching: find.byType(Container))
          .last,
    )
    .foregroundDecoration;

void main() {
  setUpAll(loadFonts);

  testWidgets('as high as a compact segmented control, its labels as far '
      'in', (tester) async {
    // It measured exactly as the pill did while the chat header's fold
    // was built around it (ADR 0071); the header has its own control now
    // (ADR 0111), whose picked label is semibold, so only the height and
    // the first label's place are held. A form's own is regular now, a
    // step taller (ADR 0122).
    viewport(tester, const Size(800, 300));
    await tester.pumpWidget(
      _themed(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ControlScale.compact(
              child: Segmented(value: 0, segments: _labels, onChanged: (_) {}),
            ),
            _tabs((_) {}),
          ],
        ),
      ),
    );
    final pill = tester.getRect(find.byType(Segmented<int>));
    final tabs = tester.getRect(find.byType(PlainTabs<int>));
    expect(tabs.height, pill.height);
    final first = find.text(_labels.first.$2);
    expect(
      tester.getTopLeft(first.last).dx - tabs.left,
      tester.getTopLeft(first.first).dx - pill.left,
    );
  });

  testWidgets('fill takes its row, the line on the row’s bottom edge', (
    tester,
  ) async {
    viewport(tester, const Size(800, 300));
    await tester.pumpWidget(
      _themed(
        SizedBox(height: 33, child: Row(children: [_tabs((_) {}, fill: true)])),
      ),
    );
    final tabs = tester.getRect(find.byType(PlainTabs<int>));
    expect(tabs.height, 33);
    final line = find.descendant(
      of: find.byType(TabFace),
      matching: find.byType(Positioned),
    );
    expect(line, findsOneWidget);
    expect(tester.getRect(line).bottom, tabs.bottom);
    expect(tester.getRect(line).height, 2);
    expect(tester.getCenter(find.text('Chat')).dy, tabs.center.dy);
  });

  testWidgets('a click and the keyboard pick; focus wears the ring', (
    tester,
  ) async {
    viewport(tester, const Size(800, 300));
    final picked = <int>[];
    await tester.pumpWidget(_themed(_tabs(picked.add)));
    await tester.tap(find.text('Changes 12'));
    expect(picked, [1]);

    expect(_ring(tester, 'Chat'), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_ring(tester, 'Chat'), isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_ring(tester, 'Chat'), isNull);
    expect(_ring(tester, 'Changes 12'), isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(picked, [1, 1]);
  });

  testWidgets('says which one shows', (tester) async {
    viewport(tester, const Size(800, 300));
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_themed(_tabs((_) {})));
    expect(
      tester.getSemantics(find.text('Chat')),
      isSemantics(label: 'Chat', isSelected: true),
    );
    expect(
      tester.getSemantics(find.text('Changes 12')),
      isSemantics(label: 'Changes 12', isSelected: false),
    );
    semantics.dispose();
  });
}
