// A diff's find in a real browser, whose lowering of a dotted capital I
// makes two code units of one: the line is still looked in, at the
// line's own offsets.
// Run with: flutter test --platform chrome test/web
@TestOn('browser')
library;

import 'package:diff_view/diff_view.dart';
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
    final hits = findInDiff(
      diff.lines.lineAt,
      doc.oldLineCount,
      doc.newLineCount,
      'OFFICE',
    );
    expect(
      [for (final h in hits.steps) (h.side, h.line, h.start, h.length)],
      [(PaneSide.old, 0, 10, 6), (PaneSide.neu, 0, 10, 6)],
    );
  });
}
