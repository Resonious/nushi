import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/transcript_find.dart';
import 'package:nushi/flutter_ui.dart';

import 'harness.dart';

// Typing in a long chat's find goes to a match near the top of what's
// loaded, so earlier messages load and the bar says so under its field.
// The field is the same one before, while and after: one built anew has
// the focus and no keyboard, so nothing more could be typed.
void main() {
  testWidgets("the field stays as the bar's line comes and goes", (
    tester,
  ) async {
    final chatFind = Find()..open();
    addTearDown(chatFind.dispose);
    Future<void> bar({bool loading = false, VoidCallback? loadAll}) =>
        tester.pumpWidget(
          themed(
            Center(
              child: FindBar(chatFind, loading: loading, loadAll: loadAll),
            ),
          ),
        );
    EditableTextState field() => tester.state(find.byType(EditableText));
    await bar();
    await tester.pump();
    final first = field();
    await tester.enterText(find.byType(TextField), 'f');

    await bar(loading: true);
    expect(find.text('Loading earlier messages…'), findsOneWidget);
    expect(field(), same(first));

    await bar(loadAll: () {});
    expect(find.text('Load all'), findsOneWidget);
    expect(field(), same(first));

    await bar();
    expect(field(), same(first));
    expect(chatFind.focus.hasFocus, isTrue);
    expect(first.textEditingValue.text, 'f');
  });

  testWidgets('⏎ does what submit says in place of a step while it is set; '
      "a query set while the field isn't focused shows in it", (tester) async {
    final f = Find()..open();
    addTearDown(f.dispose);
    final away = FocusNode(debugLabel: 'away');
    addTearDown(away.dispose);
    await tester.pumpWidget(
      themed(
        Column(
          children: [
            FindBar(f),
            Focus(focusNode: away, child: const SizedBox.square(dimension: 8)),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'tide');
    f.found(['e 0', 'e 1', 'e 2']);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(f.at, 1, reason: 'a step');
    var done = 0;
    f.submit = () => done++;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect((done, f.at), (1, 1));
    f
      ..submit = null
      ..query = 'tidal';
    await tester.pump();
    EditableTextState field() => tester.state(find.byType(EditableText));
    expect(field().textEditingValue.text, 'tide', reason: 'typing wins');
    away.requestFocus();
    await tester.pump();
    f.query = 'pool';
    await tester.pump();
    expect(field().textEditingValue.text, 'pool');
  });
}
