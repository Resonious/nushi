import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/fakes.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-STRUT', () {
    // B-STRUT-4: every ParagraphStyle and every run carries the locale.
    testWidgets('every paragraph carries the locale', (t) async {
      final c = testController(
        'let name = "ja";\n日本語の行\n\tindented かな\n',
        language: 'go',
        syntax: oneSpan,
      );
      await pumpCode(t, c, whitespace: true, indentGuides: true);
      await settleWork(t);
      expect(CodeTextStats.paragraphsBuilt, greaterThan(0));
      expect(CodeTextStats.localesMissing, 0);
    });
  }, skip: 'lane (a)');
}
