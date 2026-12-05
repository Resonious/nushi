import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/transcript/items.dart' show ItemView;

/// The transcript's scroll: the first list under [under], the transcript's
/// selection area unless given.
ScrollPosition transcriptScroll(
  WidgetTester tester, {
  Type under = SelectionArea,
}) => tester
    .state<ScrollableState>(
      find
          .descendant(of: find.byType(under), matching: find.byType(Scrollable))
          .first,
    )
    .position;

/// The first message or step whose top shows in the transcript.
Element firstShownItem(WidgetTester tester) {
  final top = tester.getRect(find.byType(SelectionArea)).top;
  return find
      .byType(ItemView)
      .evaluate()
      .firstWhere((e) => topOf(tester, e) >= top);
}

/// Where [e]'s top is in the window.
double topOf(WidgetTester tester, Element e) =>
    tester.getRect(find.byElementPredicate((x) => x == e)).top;
