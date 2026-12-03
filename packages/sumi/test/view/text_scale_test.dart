import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/testing.dart';

import '../support/widget/surface.dart';

void main() {
  group('B-A11Y', () {
    // B-A11Y-3: the text scaler drives size, row height and digits in
    // both modes (the web is read-only, B.13).
    testWidgets('scales', (t) async {
      for (final readOnly in [true, if (!kIsWeb) false]) {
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

    // B-A11Y-3, B.2.7: unwrapped, where the width does not change, a text
    // size change still lays lines out again at the new size.
    testWidgets('unwrapped lines take the new size', (t) async {
      final c = testController('alpha beta gamma');
      await pumpCode(t, c, wrap: false);
      final plain = codeBox(t).rowsInView.pieces.first.layout.widthPx;
      await pumpCode(
        t,
        c,
        wrap: false,
        textScaler: const TextScaler.linear(1.5),
      );
      final scaled = codeBox(t).rowsInView.pieces.first.layout.widthPx;
      expect(scaled, closeTo(1.5 * plain, 1));
    });
  });
}
