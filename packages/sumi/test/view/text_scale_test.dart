import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/testing.dart';

import '../support/widget/surface.dart';

void main() {
  group('B-A11Y', () {
    // B-A11Y-3: the text scaler drives size, row height and digits in
    // both modes.
    testWidgets('scales', (t) async {
      for (final readOnly in [true, false]) {
        final c = testController(codeLines(200), readOnly: readOnly);
        await pumpCode(t, c);
        final plain = codeBox(t).geometry!;
        await pumpCode(t, c, textScaler: const TextScaler.linear(1.5));
        final scaled = codeBox(t).geometry!;
        expect(scaled.lineHeight, (1.5 * 12 * (17 / 12)).round());
        expect(
          scaled.gutter.numbers.width,
          greaterThan(plain.gutter.numbers.width),
        );
        await t.pumpWidget(const SizedBox());
      }
    });
  }, skip: 'lane (a)');
}
