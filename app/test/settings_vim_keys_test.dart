import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/conventions.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/native.dart';
import 'package:nushi/place.dart';
import 'package:nushi/settings.dart';
import 'package:nushi/settings_rows.dart';

import 'fake_daemon.dart';
import 'settings_harness.dart';
import 'shortcuts_harness.dart';

// The Vim keys setting in Settings (ADR 0157): its row in General's Chats
// group, read live, and the group of its keys in Keyboard shortcuts,
// listed only while it is on.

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

  testWidgets("the Vim keys row's words name the enter and stop keys as "
      'bound, following a change at once', (tester) async {
    native.conventions = macConventions;
    final d = await FakeDaemon([]).connect(tester);
    await pumpSettings(tester, d, SettingsSection.general);
    vimBindings.value = {
      'enter': ['Ctrl+J'],
      'stop': ['Ctrl+G'],
    };
    await tester.pump();
    expect(
      find.text(
        '⌃J in the message box moves a cursor into the transcript to '
        'select text from the keyboard.',
      ),
      findsOne,
    );
    expect(find.text('⌃G stops the turn instead of Esc.'), findsOne);
    d.dispose();
  });

  testWidgets('Keyboard shortcuts lists the Vim keys while the setting is '
      'on, and Stop as ⌃C in Fixed then, Rewind gone', (tester) async {
    final d = await shortcutsPage(tester);
    expect(find.text('Vim keys'), findsNothing);
    expect(find.byKey(const ValueKey('shortcut-fixed-Rewind')), findsOne);
    vimKeys.value = true;
    await tester.pumpAndSettle();
    expect(find.text('Vim keys'), findsOne);
    for (final (label, keys) in [
      ('Left, down, up, right', 'H J K L'),
      ('First character', 'GG'),
      ('Last character', '⇧G'),
      ('Half a view down, up', '⌃D ⌃U'),
      ('A view down, up', '⌃F ⌃B ⇟ ⇞'),
      ('Top, middle, bottom of the view', '⇧H ⇧M ⇧L'),
      ('The line to the middle, top, bottom', 'ZZ ZT ZB'),
      ('Find, next, back', '/ N ⇧N'),
      ('Find the word', '*'),
      ('Visual line', '⇧V'),
      ('Select inside, around an object', 'I A'),
      ('Object: word, big word, block', 'W ⇧W P'),
      ('Object: quoted text', '" \' `'),
      ('Object: bracketed text', '( ) [ ] { } < >'),
      ('Back to the message box', 'I A ⇧A ⇧I'),
    ]) {
      final row = find.byKey(ValueKey('shortcut-fixed-$label'));
      expect(row, findsOne, reason: label);
      expect(
        find.descendant(of: row, matching: find.text(keys, findRichText: true)),
        findsOne,
        reason: label,
      );
    }
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('shortcut-fixed-Stop')),
        matching: find.text('⌃C', findRichText: true),
      ),
      findsOne,
    );
    expect(find.byKey(const ValueKey('shortcut-fixed-Rewind')), findsNothing);
    vimKeys.value = false;
    await tester.pumpAndSettle();
    expect(find.text('Vim keys'), findsNothing);
    d.dispose();
  });

  testWidgets('where Control is the command key, a view down and up is '
      'Page Down and Page Up alone: Ctrl+F finds there', (tester) async {
    native.conventions = linuxConventions;
    final d = await shortcutsPage(tester);
    vimKeys.value = true;
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('shortcut-fixed-A view down, up')),
        matching: find.text('Page Down Page Up', findRichText: true),
      ),
      findsOne,
    );
    vimKeys.value = false;
    await tester.pumpAndSettle();
    d.dispose();
  });
}
