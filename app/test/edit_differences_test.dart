import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/settings.dart';

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'ime_helpers.dart';
import 'sumi_edit_helpers.dart';

// The known differences of the new editor from re_editor that show in the
// app (spec C.4.5, S4 rows), each asserted plainly on the new engine; the
// old engine's side stays in the tests it has today. Lane (f) also runs
// the S4 files of C.4.6 under both engines.

void main() {
  setUpAll(loadFonts);

  group('known differences', () {
    // Decision 11 (C9): history is kept through a merge from disk, cut
    // only at the first step the merge touches; re_editor cleared it.
    testWidgets('a merge keeps the undo steps it does not touch', (
      tester,
    ) async {
      final (d, fake) = await openSumiEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      final c = await focusSumi(tester, offset: 0);
      await typeDeltas(tester, '// top\n');
      fake.putFile('main.go', utf8.encode('$goSource// end\n'));
      await tester.pumpAndSettle();
      expect(sumiText(tester), '// top\n$goSource// end\n');
      expect(find.text('Merged a change from disk'), findsOneWidget);
      expect(c.canUndo, isTrue);
      c.undo();
      await tester.pump();
      expect(sumiText(tester), '$goSource// end\n');
      await endEditor(tester, d);
    }, variant: onMac);

    // FX8: the editor scales with the app's text size; re_editor drew with
    // no scaling.
    testWidgets('the editor scales with the text size', (tester) async {
      final (d, _) = await openSumiEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      final c = sumiController(tester);
      final row = c.globalRectOfLines(0, 0)!.height;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      final scaled = c.globalRectOfLines(0, 0)!.height;
      expect(scaled, greaterThan(row * 1.4));
      expect(scaled, lessThan(row * 1.6));
      await endEditor(tester, d);
    }, variant: onMac);

    // SV4 on the new engine: the window going inactive saves the edit.
    testWidgets('the window going inactive saves', (tester) async {
      final (d, fake) = await openSumiEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      await focusSumi(tester, offset: 0);
      await typeDeltas(tester, '// top\n');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(fake.writes, hasLength(1));
      expect(newEditorOn, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await endEditor(tester, d);
    }, variant: onMac);
  }, skip: 'lane (f)');
}
