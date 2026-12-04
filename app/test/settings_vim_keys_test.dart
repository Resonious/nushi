import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/conventions.dart';
import 'package:nushi/native.dart';
import 'package:nushi/place.dart';
import 'package:nushi/settings.dart';
import 'package:nushi/settings_rows.dart';

import 'fake_daemon.dart';
import 'settings_harness.dart';

// The Vim keys setting in Settings (ADR 0157): its row in General's Chats
// group, read live.

/// The Vim keys row's switch.
Finder get _switch => find.descendant(
  of: find.ancestor(
    of: find.text('Vim keys'),
    matching: find.byType(SettingsRow),
  ),
  matching: find.byType(SettingsSwitch),
);

void main() {
  setUpAll(loadFonts);

  for (final (platform, conventions, ctrlC) in [
    ('the Mac', macConventions, '⌃C'),
    ('Linux', linuxConventions, 'Ctrl+C'),
  ]) {
    testWidgets('on $platform, General has a Vim keys row that says what '
        'Esc and $ctrlC do, and its switch turns the setting on and off', (
      tester,
    ) async {
      native.conventions = conventions;
      final d = await FakeDaemon([]).connect(tester);
      await pumpSettings(tester, d, SettingsSection.general);
      expect(
        find.text(
          'Esc in the message box moves a cursor into the transcript to '
          'select text from the keyboard.',
        ),
        findsOne,
      );
      expect(find.text('$ctrlC stops the turn instead of Esc.'), findsOne);
      expect(tester.widget<SettingsSwitch>(_switch).value, isFalse);
      await tester.tap(_switch);
      await tester.pumpAndSettle();
      expect(vimKeys.value, isTrue);
      await tester.tap(_switch);
      await tester.pumpAndSettle();
      expect(vimKeys.value, isFalse);
      // Changed elsewhere, the row shows it.
      vimKeys.value = true;
      await tester.pump();
      expect(tester.widget<SettingsSwitch>(_switch).value, isTrue);
      d.dispose();
    });
  }
}
