import 'package:sumi/testing.dart';
import 'package:test/test.dart';

import 'driver.dart';

void main() {
  setUp(CoreStats.reset);

  // HI1.
  test('undo and redo match the model', skip: 'lane (i)', () {
    for (var seed = 1; seed <= 50; seed++) {
      final opening = mixedEndings(12, seed: seed);
      final d = Driver(opening);
      addTearDown(d.model.dispose);
      final list = ops(seed, 150, mix: OpMix.text);
      final wrong = d.run(list);
      expect(wrong, isNull, reason: 'seed $seed: ${opsLiteral(list)}');
      final undone = <String>[];
      while (d.model.undo()) {
        undone.add(d.model.doc.toRawString());
      }
      expect(d.model.doc.toRawString(), opening, reason: 'seed $seed');
      for (final text in undone.reversed.skip(1)) {
        expect(d.model.redo(), isTrue);
        expect(d.model.doc.toRawString(), text, reason: 'seed $seed');
      }
      d.apply(const TypeGrapheme('z'));
      expect(d.model.canRedo, isFalse, reason: 'a new edit clears redo');
    }
  });
}
