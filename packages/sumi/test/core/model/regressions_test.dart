import 'package:sumi/testing.dart';
import 'package:test/test.dart';

import 'driver.dart';

/// Shrunk fuzz failures, pasted from a failure message: the opening text
/// and the op list. Each replays with the fuzz's checks after every op.
final List<(String, List<Op>)> _pinned = [
  ('', const [TypeGrapheme('a'), Newline(), Undo(), Redo()]),
  ('a\r\nb', const [MoveCaret(4), Newline(), Paste('x\ry'), Undo()]),
  // A cancelled composition left history alone (07adc7b83).
  (
    mixedEndings(10, seed: 80),
    const [
      SetSelection(509728830, 759510819),
      TypeGrapheme('b'),
      Undo(),
      ComposeStart(),
      ComposeUpdate('\u{e9}'),
      Cancel(),
    ],
  ),
  // Undo then redo put back the selection the other found (e76fe66b9).
  (
    mixedEndings(10, seed: 14),
    const [Newline(), SetSelection(631765098, 458905888), Undo(), Redo()],
  ),
  // An external edit kept line and column at a replaced range's edges
  // (4a8912c11).
  (
    mixedEndings(10, seed: 25),
    const [
      Replace(
        522697380,
        989446698,
        '\u{e2a}\u{e27}\u{e31}\u{e2a}\u{e14}\u{e35}',
      ),
      Delete(533538025, 432140407),
      Replace(773188219, 236390938, '\u{feff}'),
      SetSelection(1028248056, 756419496),
      External([(fromLine: 875738792, toLine: 1, rawLines: [])]),
    ],
  ),
];

void main() {
  setUp(CoreStats.reset);

  test('pinned cases replay', () {
    for (final (raw, list) in _pinned) {
      final d = Driver(raw);
      addTearDown(d.model.dispose);
      expect(d.run(list), isNull, reason: opsLiteral(list));
    }
  });
}
