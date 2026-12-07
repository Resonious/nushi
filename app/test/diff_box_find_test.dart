import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/changes_find.dart';
import 'package:nushi/changes/diff_box.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';

import 'harness.dart';

// A diff's find keeps its current hit by its side, line and start, as its
// keys name it: through a reload with an edit above it (an unchanged
// line made two, which moves the segments after it) and through a box
// made again for the same file (the Changes tab left and come back to).

const _old = 'a\nx s\ny s\n';

Future<void> _box(
  WidgetTester tester,
  ChangesFind f,
  String newText, {
  Key? key,
}) async {
  await tester.pumpWidget(
    themed(
      DiffBox(
        FileChange(path: 'notes.txt', oldText: _old, newText: newText),
        key: key,
        fit: false,
        find: f,
      ),
    ),
  );
  await tester.pump(); // the search, after the frame it was asked in
  await tester.pump(); // the hit gone to
}

void main() {
  testWidgets('a reload with an edit above the current hit keeps it', (
    tester,
  ) async {
    final f = ChangesFind();
    addTearDown(f.dispose);
    await _box(tester, f, 'a\nx s\ny s\nz\n');
    f
      ..open()
      ..query = 's';
    await tester.pump();
    expect(f.hits, ['1:1:2', '1:2:2']);
    f.step(1);
    expect(f.current, '1:2:2');
    // Line 0 edited: the unchanged line before the hits is now two.
    await _box(tester, f, 'b\nx s\ny s\nz\n');
    expect(f.hits, ['1:1:2', '1:2:2']);
    expect(f.current, '1:2:2');
    expect(f.count, '2 of 2');
  });

  testWidgets('a box made again for the file keeps the current hit', (
    tester,
  ) async {
    final f = ChangesFind();
    addTearDown(f.dispose);
    await _box(tester, f, 'a\nx s\ny s\nz\n', key: const ValueKey(1));
    f
      ..open()
      ..query = 's';
    await tester.pump();
    f.step(1);
    expect(f.current, '1:2:2');
    await _box(tester, f, 'a\nx s\ny s\nz\n', key: const ValueKey(2));
    expect(f.current, '1:2:2');
    expect(f.count, '2 of 2');
  });
}
