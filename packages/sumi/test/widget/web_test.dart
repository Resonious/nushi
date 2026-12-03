@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/work/sliced_executor.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

void main() {
  group('B.13', () {
    // The web is read-only: no TextInputConnection, no soft keyboard, and
    // background work on the SlicedExecutor.
    testWidgets('read only on web', (t) async {
      final c = testController('alpha\nbeta');
      await pumpFocused(t, c);
      expect(t.testTextInput.hasAnyClients, isFalse);
      expect(CodeText.readOnlyAt(t.element(find.byType(CodeText))), isNull);
      final saved = debugDefaultExecutor;
      debugDefaultExecutor = null;
      addTearDown(() => debugDefaultExecutor = saved);
      expect(platformExecutor(), isA<SlicedExecutor>());
    });
  }, skip: 'lane (c)');
}
