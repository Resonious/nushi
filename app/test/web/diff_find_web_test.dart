// A diff's find in a real browser, whose lowering of a dotted capital I
// makes two code units of one: the line is still looked in, at the
// line's own offsets.
// Run with: flutter test --platform chrome test/web
@TestOn('browser')
library;

import 'package:diff_view/diff_view.dart';
import 'package:find/find.dart' show Query;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/diff_find.dart';

void main() {
  test('a diff finds text on a line with a dotted capital I', () {
    final diff = TextDiff.compute(
      'Old İzmir office\n',
      'New İzmir office\n',
      path: 'f',
    );
    final doc = diff.document;
    final haystack = DiffHaystack(
      diff.lines.lineAt,
      doc.oldLineCount,
      doc.newLineCount,
    );
    final q = Query('OFFICE');
    expect(
      [
        for (var i = 0; i < haystack.length; i++)
          for (final (start, end) in q.hitsIn(haystack.textOf(i)))
            (haystack.sideOf(i), haystack.lineOf(i), start, end - start),
      ],
      [(PaneSide.old, 0, 10, 6), (PaneSide.neu, 0, 10, 6)],
    );
  });
}
