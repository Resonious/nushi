import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/surface.dart';

/// The screen y of [line]'s first row, or null when it is not laid out.
double? _yOf(WidgetTester t, int line) {
  for (final p in codeBox(t).rowsInView.pieces) {
    if (p.line == line && p.chunk == 0) return p.top;
  }
  return null;
}

void main() {
  group('B-SCROLL-10', () {
    // K17: a merge replacing lines 75,000 to 224,999 of an editable view
    // keeps the anchor's screen y exactly, for an anchor above the range
    // and one below it, and shapes at most R lines.
    testWidgets('anchor through a merge', (t) async {
      final raw = codeLines(300000);
      final replaced = [
        for (var i = 0; i < 150000; i++) 'merged ${i.toRadixString(36)}\n',
      ];
      for (final (top, shifted) in [(1000, 1000), (250000, 250000)]) {
        // Editable but on the web, which is read-only only (decision 4).
        final c = testController(raw, readOnly: kIsWeb);
        await pumpCode(t, c, wrap: false);
        c.goTo(top);
        await t.pump();
        await t.pump();
        final y = _yOf(t, top);
        expect(y, isNotNull);
        CodeTextStats.linesShaped = 0;
        final writes = CoreStats.indexWrites;
        c.applyExternal([
          (fromLine: 75000, toLine: 225000, rawLines: replaced),
        ]);
        await t.pump();
        expect(_yOf(t, shifted), y, reason: 'anchor at $top');
        expect(CodeTextStats.linesShaped, lessThanOrEqualTo(surfaceBudget));
        expect(CoreStats.indexWrites - writes, lessThanOrEqualTo(469518));
        await t.pumpWidget(const SizedBox());
      }
    });
  });
}
