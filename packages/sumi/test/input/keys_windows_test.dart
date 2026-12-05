import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget/editing.dart';
import '../support/widget/keys.dart';

final TargetPlatformVariant _windows = TargetPlatformVariant.only(
  TargetPlatform.windows,
);

void main() {
  group('B-TABLE-2', () {
    for (final r in pcMoves()) {
      testWidgets(r.name, (t) => runRow(t, r), variant: _windows);
    }
    // Alt+← and Alt+→ are Linux's only: on Windows they move nothing.
    testWidgets('no alt arrows', (t) async {
      await runRow(
        t,
        row(
          'Alt+←',
          LogicalKeyboardKey.arrowLeft,
          alt: true,
          expect: toOffset((d) => 5),
        ),
      );
    }, variant: _windows);
  });

  group('B-TABLE-2 (editable moves)', () {
    // The move rows on an editable view: handled in Dart, by key (the
    // engine's own Home, End and arrows act on the input window only).
    // The web is read-only (decision 4).
    for (final r in pcMoves()) {
      testWidgets(r.name, (t) async {
        if (kIsWeb) return;
        await runEditableRow(t, r);
      }, variant: _windows);
    }
  });
}
