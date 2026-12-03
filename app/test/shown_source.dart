import 'package:flutter/widgets.dart' show Focus;
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

/// The source text the code view in [tester]'s tree shows, read from its
/// controller through the scope sumi's `CodeText` puts above its view:
/// painted source has no text widget for `find.text` to see (spec C.4.2).
/// The text's lines joined with `\n`.
String shownSource(WidgetTester tester) {
  final inside = find
      .descendant(of: find.byType(CodeText), matching: find.byType(Focus))
      .first;
  return CodeText.maybeOf(tester.element(inside))!.controller.document.text;
}
