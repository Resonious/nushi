import 'package:sumi/testing.dart';
import 'package:test/test.dart';

import 'driver.dart';

/// Shrunk fuzz failures, pasted from a failure message: the opening text
/// and the op list.
const List<(String, List<Op>)> _pinned = [
  ('', [TypeGrapheme('a'), Newline(), Undo(), Redo()]),
  ('a\r\nb', [MoveCaret(4), Newline(), Paste('x\ry'), Undo()]),
];

void main() {
  setUp(CoreStats.reset);

  test('pinned cases replay', skip: 'lane (i)', () {
    for (final (raw, list) in _pinned) {
      final d = Driver(raw);
      addTearDown(d.model.dispose);
      expect(d.run(list), isNull, reason: opsLiteral(list));
    }
  });
}
