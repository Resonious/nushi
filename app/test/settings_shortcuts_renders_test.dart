// Settings › Keyboard shortcuts drawn at full size in the app, wide and
// narrow, dark and light, on the Mac and on Linux (where a chosen key's
// words are long), in each state a row has: an edited row with the
// pointer off it and on it, listening, a clash, a refusal, keys not
// used, the page's end, partway down (its head kept in view), and
// searches by name, by key and finding nothing. Renders to look at
// (`make renders`), and what they show checked as they're drawn.
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/key_choice.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/settings/settings_rows.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'settings_harness.dart';
import 'shortcuts_harness.dart';

void main() {
  setUpAll(loadFonts);

  for (final (size, w) in [
    (const Size(1700, 1000), 'wide'),
    (const Size(720, 900), 'narrow'),
  ]) {
    for (final b in renderThemes) {
      testWidgets('renders, $w, ${b.name}', (tester) async {
        final linux = defaultTargetPlatform == TargetPlatform.linux;
        if (linux) shortcutsOnLinux();
        final command = linux ? ctrlKey : metaKey;
        final name =
            'settings_shortcuts_${linux ? 'linux' : 'mac'}_${w}_'
            '${b.name}';
        // New chat edited: on Linux a long key, as Ctrl+Alt+Shift+Page Up.
        shortcutKeys.value = {
          'newChat': linux ? 'Alt+Shift+Cmd+PageUp' : 'Shift+Cmd+N',
        };
        final d = await pumpSettingsApp(
          tester,
          settingsFake(),
          SettingsSection.shortcuts,
          size: size,
          brightness: b,
        );
        // [id]'s row a third of the way down, its neighbours in sight.
        Future<void> toward(String id) async {
          await Scrollable.ensureVisible(
            tester.element(rowOf(id)),
            alignment: 0.3,
          );
          await tester.pumpAndSettle();
        }

        Future<void> shot(String state) async {
          expect(tester.takeException(), isNull, reason: state);
          expectTextInside(tester, size.width);
          await render(tester, find.byType(NushiApp), '${name}_$state');
        }

        await shot('top');
        // The pointer on the edited row.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(rowOf('newChat')));
        await tester.pumpAndSettle();
        await shot('hover');
        await mouse.moveTo(const Offset(1, 1));
        await tester.pumpAndSettle();
        await mouse.removePointer();
        await toward('closeTab');
        await tester.tap(keyOf('closeTab'));
        await tester.pumpAndSettle();
        expect(shortcutRecording.value, isTrue);
        await shot('listening');
        await pressKey(tester, LogicalKeyboardKey.keyS, [command]);
        await toward('closeTab');
        await shot('clash');
        await tapIt(
          tester,
          find.byKey(const ValueKey('shortcut-cancel-closeTab')),
        );
        await recordKey(tester, 'closeTab', LogicalKeyboardKey.keyC, [command]);
        await toward('closeTab');
        await shot('refused');
        await pressKey(tester, LogicalKeyboardKey.escape);
        // Keys not used (a saved key refused, a default another holds),
        // and a note (on Linux a terminal keeps Ctrl+Alt+R).
        shortcutKeys.value = {
          ...shortcutKeys.value,
          'sidebar': 'Cmd+K',
          'find': 'Cmd+C',
          'reloadPage': 'Alt+Cmd+R',
        };
        await tester.pumpAndSettle();
        // The page's list (not the search field's own scrollable).
        final page = find
            .descendant(
              of: find.descendant(
                of: find.byType(SettingsPage),
                matching: find.byType(CustomScrollView),
              ),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          rowOf('palette'),
          -300,
          scrollable: page,
        );
        await toward('find');
        await shot('notused');
        await tester.scrollUntilVisible(
          find.text('Quit'),
          300,
          scrollable: page,
        );
        await tester.pumpAndSettle();
        await shot('end');
        // Partway down: the title, Reset all and the search stay in view.
        shortcutKeys.value = {
          'newChat': linux ? 'Alt+Shift+Cmd+PageUp' : 'Shift+Cmd+N',
        };
        await Scrollable.ensureVisible(tester.element(rowOf('find')));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byKey(const ValueKey('shortcuts-search'))).top,
          lessThan(150),
        );
        await shot('scrolled');
        // Searches: by name, by a key in words, and one finding nothing.
        final search = find.byKey(const ValueKey('shortcuts-search'));
        for (final (state, query) in [
          ('search_name', 'tab'),
          ('search_key', linux ? 'ctrl tab' : 'cmd k'),
          ('search_none', 'xyzzy'),
        ]) {
          await tester.enterText(search, query);
          await tester.pumpAndSettle();
          await shot(state);
        }
        expect(find.text('Nothing matches'), findsOneWidget);
        await tester.enterText(search, '');
        await tester.pumpAndSettle();
        // The long key on the sidebar's New chat too.
        if (b == Brightness.dark) {
          d.select('a');
          await tester.pumpAndSettle();
          await render(
            tester,
            find.byType(NushiApp),
            'sidebar_long_key_${linux ? 'linux' : 'mac'}_$w',
          );
        }
        d.dispose();
      }, variant: macAndLinux);
    }
  }
}
