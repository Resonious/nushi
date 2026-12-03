import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

import 'driver.dart';

void main() {
  setUp(CoreStats.reset);

  // HI1.
  test('undo and redo match the model', () {
    for (var seed = 1; seed <= 50; seed++) {
      final opening = mixedEndings(12, seed: seed);
      final d = Driver(opening);
      addTearDown(d.model.dispose);
      final list = ops(seed, 150, mix: OpMix.text);
      final wrong = d.run(list);
      expect(wrong, isNull, reason: 'seed $seed: ${opsLiteral(list)}');
      // Undo all through the driver, so the oracle checks text and
      // selection after each step; each state before an undo must come
      // back after the matching redo, the last one included.
      final before = <(String, CodeSelection)>[];
      final redoLeft = d.model.canRedo;
      while (d.model.canUndo) {
        before.add((d.model.doc.toRawString(), d.model.selection));
        d.apply(const Undo());
        expect(d.check(), isNull, reason: 'seed $seed: undo');
      }
      expect(d.model.doc.toRawString(), opening, reason: 'seed $seed');
      for (final (raw, selection) in before.reversed) {
        expect(d.model.canRedo, isTrue, reason: 'seed $seed');
        d.apply(const Redo());
        expect(d.check(), isNull, reason: 'seed $seed: redo');
        expect(d.model.doc.toRawString(), raw, reason: 'seed $seed');
        expect(d.model.selection, selection, reason: 'seed $seed');
      }
      expect(d.model.canRedo, redoLeft, reason: 'seed $seed');
      d.apply(const TypeGrapheme('z'));
      expect(d.model.canRedo, isFalse, reason: 'a new edit clears redo');
    }
  });
}
