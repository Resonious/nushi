import 'package:diff_view/diff_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/diff_box.dart';
import 'package:nushi/changes/review.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/tool_calls.dart';

import 'harness.dart';

void main() {
  Widget box(FileChange c) => themed(DiffBox(c, fit: false));

  testWidgets('a long diff is computed off the UI thread', (tester) async {
    final old = [for (var i = 0; i < 3000; i++) 'line $i'].join('\n');
    final change = FileChange(
      path: 'a.txt',
      oldText: old,
      newText: '$old\nmore',
    );
    await tester.pumpWidget(box(change));
    expect(find.byType(Center), findsOneWidget); // still computing
    await untilReal(tester, () => find.byType(Center).evaluate().isEmpty);
  });

  testWidgets('an appearance change, or the app rebuilt with the same '
      'theme, keeps the diff as it was unfolded and scrolled', (tester) async {
    final old = [for (var i = 0; i < 400; i++) 'line $i'].join('\n');
    final change = FileChange(
      path: 'a.txt',
      oldText: old,
      newText: '$old\nmore',
    );
    final mode = ValueNotifier(ThemeMode.dark);
    final rebuilds = ValueNotifier(0);
    addTearDown(mode.dispose);
    addTearDown(rebuilds.dispose);
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: Listenable.merge([mode, rebuilds]),
        builder: (context, _) => MaterialApp(
          theme: NushiTheme.forTheme(nushiTheme, Brightness.light),
          darkTheme: NushiTheme.forTheme(nushiTheme, Brightness.dark),
          themeMode: mode.value,
          home: Scaffold(body: DiffBox(change, fit: false)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The unchanged lines unfolded, and scrolled into.
    tester
        .widget<SideBySideDiff>(find.byType(SideBySideDiff))
        .controller
        .toggleFold(0, all: true);
    await tester.pumpAndSettle();
    ScrollPosition pos() => tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .map((s) => s.position)
        .reduce((a, b) => a.maxScrollExtent >= b.maxScrollExtent ? a : b);
    expect(pos().maxScrollExtent, greaterThan(2000));
    pos().jumpTo(2000);
    await tester.pump();
    // The same mode, rebuilt (a theme file touched).
    rebuilds.value++;
    await tester.pumpAndSettle();
    expect(pos().pixels, 2000);
    mode.value = ThemeMode.light;
    await tester.pumpAndSettle();
    expect(pos().pixels, 2000);
  });

  testWidgets('a change too long to diff says so', (tester) async {
    final huge = List.filled(maxDiffLines + 1, 'x').join('\n');
    final change = FileChange(
      path: 'a.lock',
      oldText: huge,
      newText: '$huge\ny',
    );
    await tester.pumpWidget(box(change));
    expect(find.textContaining('Too long to diff'), findsOneWidget);
    expect(lineCounts(change), (1, 0));
  });

  testWidgets("the same file in another view shows that view's comments", (
    tester,
  ) async {
    final change = FileChange(
      path: 'f.txt',
      oldText: 'a\nb\n',
      newText: 'a\nB\n',
    );
    setComments('c', [
      ReviewComment(
        id: '1',
        where: 'uncommitted',
        path: 'f.txt',
        old: false,
        start: 2,
        end: 2,
        quote: 'B',
        text: 'why?',
      ),
    ]);
    addTearDown(() => setComments('c', []));
    Widget view(String where) => themed(
      DiffBox(
        change,
        key: const ValueKey('f.txt'),
        fit: false,
        review: (chat: 'c', where: where, agent: 'Claude'),
      ),
    );
    await tester.pumpWidget(view('uncommitted'));
    await tester.pump();
    expect(find.text('why?'), findsOneWidget);
    await tester.pumpWidget(view('branch'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('why?'), findsNothing);
  });

  testWidgets('the diff has a scrollbar the mouse drags', (tester) async {
    viewport(tester, const Size(600, 400));
    // Every line changed: none folded away.
    String text(String s) => [for (var i = 0; i < 400; i++) '$s $i'].join('\n');
    await tester.pumpWidget(
      box(FileChange(path: 'a.txt', oldText: text('a'), newText: text('b'))),
    );
    await tester.pump();
    await tester.pump();
    final panes = tester
        .widgetList<Scrollable>(find.byType(Scrollable))
        .map((s) => s.controller!)
        .toList();
    expect(panes, hasLength(2));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(300, 200));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(const Offset(594, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await mouse.down(const Offset(594, 10));
    await tester.pump();
    await mouse.moveBy(const Offset(0, 150));
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    // Both panes went down: the right one dragged, the left following.
    for (final c in panes) {
      expect(c.offset, greaterThan(1000));
    }
  }, variant: onMac);
}
