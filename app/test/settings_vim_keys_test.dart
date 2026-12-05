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
      'on, a row each to change, Stop among them and not in Fixed then, '
      'Rewind gone', (tester) async {
    final d = await shortcutsPage(tester, size: const Size(1000, 8000));
    expect(find.text('Vim keys'), findsNothing);
    expect(find.byKey(const ValueKey('shortcut-fixed-Rewind')), findsOne);
    vimKeys.value = true;
    await tester.pumpAndSettle();
    expect(find.text('Vim keys'), findsOne);
    expect(
      find.text('In the transcript, after Esc in the message box'),
      findsOne,
    );
    for (final (id, keys) in [
      ('enter', 'Esc'),
      ('down', 'j'),
      ('first', 'gg'),
      ('last', 'G'),
      ('wordEndBack', 'ge'),
      ('lineEnd', r'$'),
      ('halfDown', '⌃D'),
      ('pageDown', '⌃F'),
      ('viewTop', 'H'),
      ('scrollMiddle', 'zz'),
      ('search', '/'),
      ('searchNext', 'n'),
      ('searchWord', '*'),
      ('visualLine', 'V'),
      ('inner', 'i'),
      ('insert', 'i'),
      ('yankLine', 'yy'),
      ('escape', 'Esc'),
      ('stop', '⌃C'),
    ]) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('vim-key-$id')),
          matching: find.text(keys, findRichText: true),
        ),
        findsOne,
        reason: id,
      );
    }
    for (final (label, keys) in [
      ('Left, down, up, right', '← ↓ ↑ →'),
      ('A view down, up', '⇟ ⇞'),
      ('Count a motion', '1–9'),
      ('Copy the selection', '⌘C'),
      ('Object: word, big word, block', 'w W p'),
      ('Object: quoted text', '" \' `'),
      ('Object: bracketed text', '( ) [ ] { } < >'),
    ]) {
      final row = find.byKey(ValueKey('shortcut-fixed-$label'));
      expect(row, findsOne, reason: label);
      expect(
        find.descendant(of: row, matching: find.text(keys, findRichText: true)),
        findsOne,
        reason: label,
      );
    }
    expect(find.byKey(const ValueKey('shortcut-fixed-Stop')), findsNothing);
    expect(find.byKey(const ValueKey('shortcut-fixed-Rewind')), findsNothing);
    vimKeys.value = false;
    await tester.pumpAndSettle();
    expect(find.text('Vim keys'), findsNothing);
    expect(find.byKey(const ValueKey('shortcut-fixed-Stop')), findsOne);
    d.dispose();
  });

  testWidgets('where Control is the command key, a view down and up have '
      'no key of their own but Page Down and Page Up: Ctrl+F finds there', (
    tester,
  ) async {
    native.conventions = linuxConventions;
    final d = await shortcutsPage(tester, size: const Size(1000, 8000));
    vimKeys.value = true;
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('vim-key-pageDown')),
        matching: find.text('None'),
      ),
      findsOne,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('shortcut-fixed-A view down, up')),
        matching: find.text('Page Down Page Up', findRichText: true),
      ),
      findsOne,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('vim-key-stop')),
        matching: find.text('Ctrl+C', findRichText: true),
      ),
      findsOne,
    );
    vimKeys.value = false;
    await tester.pumpAndSettle();
    d.dispose();
  });
}
