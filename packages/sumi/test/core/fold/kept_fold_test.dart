import 'package:sumi/core.dart';
import 'package:test/test.dart';

void main() {
  // FD7.
  test('kept folds round-trip', () {
    const k = KeptFold(12, 40, 0x811c9dc5, 0);
    expect(KeptFold.fromJson(k.toJson()), k);
    expect(k.toJson(), [12, 40, 0x811c9dc5, 0]);
    for (final bad in <Object?>[
      null,
      'x',
      [1, 2, 3],
      [1, 2, 3, 4, 5],
      [1, '2', 3, 4],
      [-1, 2, 3, 4],
      [5, 5, 3, 4],
      {'header': 1},
    ]) {
      expect(() => KeptFold.fromJson(bad), throwsFormatException);
    }
  });
}
