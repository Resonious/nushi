import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/controls.dart' show Button;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/settings/shortcuts/shortcut_vim_row.dart';

import 'fake_daemon.dart';
import 'shortcuts_harness.dart';
import 'transcript_vim_app.dart' show vimType;

// Settings › Keyboard shortcuts' Vim keys rows (shortcut_vim_row.dart, ADR
// 0157): a press of a row's cap takes one key or two in turn and saves
// them at once; a clash refused with its reason in place; No key, Reset
// and Reset all; the enter and stop keys one key each; the search finding
// the rows by name and by keys.

/// [id]'s Vim keys cap.
Finder _cap(String id) => find.byKey(ValueKey('vim-key-$id'));

/// [id]'s Vim keys row.
Finder _row(String id) => find.byKey(ValueKey('vim-row-$id'));

/// What [id]'s cap shows.
String _shows(WidgetTester tester, String id) => tester
    .widgetList<Text>(
      find.descendant(of: _cap(id), matching: find.byType(Text)),
    )
    .map((t) => t.data ?? t.textSpan!.toPlainText())
    .join();

/// [text] on [id]'s row.
Finder _onRow(String id, String text) =>
    find.descendant(of: _row(id), matching: find.text(text));

/// Keyboard shortcuts with the Vim keys on, every row built.
Future<Daemon> _page(WidgetTester tester) async {
  final d = await shortcutsPage(tester, size: const Size(1000, 8000));
  vimKeys.value = true;
  await tester.pumpAndSettle();
  return d;
}

void main() {
  setUpAll(loadFonts);

  group('changing a row', () {
    testWidgets('one key, taken alone after a pause or on ⏎; two keys in '
        'turn taken at once; the cap shows the first while it waits', (
      tester,
    ) async {
      final d = await _page(tester);
      await tapIt(tester, _cap('first'));
      expect(_shows(tester, 'first'), 'Press keys…');
      await vimType(tester, 'z');
      expect(_shows(tester, 'first'), 'z…');
      expect(_onRow('first', 'A second key, or a pause for z alone'), findsOne);
      await vimType(tester, 'g');
      await tester.pumpAndSettle();
      expect(vimBindings.value, {
        'first': ['z', 'g'],
      });
      expect(_shows(tester, 'first'), 'zg');

      await tapIt(tester, _cap('swap'));
      await vimType(tester, 'q');
      expect(vimBindings.value['swap'], isNull);
      await tester.pump(vimSecondKeyWithin);
      await tester.pumpAndSettle();
      expect(vimBindings.value['swap'], ['q']);
      expect(_shows(tester, 'swap'), 'q');

      await tapIt(tester, _cap('visual'));
      await vimType(tester, 'x');
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(vimBindings.value['visual'], ['x']);
      expect(_shows(tester, 'visual'), 'x');
      d.dispose();
    });

    testWidgets('Esc while it waits for a second key changes nothing', (
      tester,
    ) async {
      final d = await _page(tester);
      await tapIt(tester, _cap('left'));
      await vimType(tester, 'q');
      await pressKey(tester, LogicalKeyboardKey.escape);
      await tester.pump(vimSecondKeyWithin);
      expect(vimBindings.value, isEmpty);
      expect(_shows(tester, 'left'), 'h');
      d.dispose();
    });

    testWidgets('the fold keys have rows of their own, Enter a fixed one; '
        "one moved to another's keys is refused, to free ones saved", (
      tester,
    ) async {
      final d = await _page(tester);
      expect(_shows(tester, 'foldOpen'), 'zo');
      expect(_shows(tester, 'foldClose'), 'zc');
      expect(_shows(tester, 'foldToggle'), 'za');
      expect(_onRow('foldOpen', 'Open fold'), findsOne);
      expect(_onRow('foldClose', 'Close fold'), findsOne);
      expect(find.text('Toggle fold'), findsNWidgets(2), reason: 'and ⏎');

      await tapIt(tester, _cap('foldClose'));
      await vimType(tester, 'zo');
      await tester.pumpAndSettle();
      expect(_onRow('foldClose', "zo is Open fold's"), findsOne);
      expect(vimBindings.value, isEmpty);
      await pressKey(tester, LogicalKeyboardKey.escape);

      await tapIt(tester, _cap('foldToggle'));
      await vimType(tester, 'zx');
      await tester.pumpAndSettle();
      expect(vimBindings.value, {
        'foldToggle': ['z', 'x'],
      });
      expect(_shows(tester, 'foldToggle'), 'zx');
      d.dispose();
    });

    testWidgets('a clash is refused with its reason in place, a prefix '
        'clash too; Esc drops the reason, and nothing was saved', (
      tester,
    ) async {
      final d = await _page(tester);
      await tapIt(tester, _cap('down'));
      await vimType(tester, 'n');
      await tester.pump(vimSecondKeyWithin);
      await tester.pumpAndSettle();
      expect(_onRow('down', "n is Find next's"), findsOne);
      expect(vimBindings.value, isEmpty);
      expect(_shows(tester, 'down'), 'j');
      await pressKey(tester, LogicalKeyboardKey.escape);
      expect(_onRow('down', "n is Find next's"), findsNothing);

      await tapIt(tester, _cap('left'));
      await vimType(tester, 'g');
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(_onRow('left', "g begins End of the word before's ge"), findsOne);
      await tapIt(tester, _cap('first'));
      await vimType(tester, 'jx');
      await tester.pumpAndSettle();
      expect(
        _onRow('first', "j is Down's, so it can't begin two keys"),
        findsOne,
      );
      expect(vimBindings.value, isEmpty);
      d.dispose();
    });

    testWidgets('j moved to n once Find next has no key; No key, Reset and '
        'Reset all bring the defaults back', (tester) async {
      final d = await _page(tester);
      await clickShown(
        tester,
        find.byKey(const ValueKey('vim-clear-searchNext')),
      );
      expect(_shows(tester, 'searchNext'), 'None');
      await tapIt(tester, _cap('down'));
      await vimType(tester, 'n');
      await tester.pump(vimSecondKeyWithin);
      await tester.pumpAndSettle();
      expect(vimBindings.value, {
        'searchNext': <String>[],
        'down': ['n'],
      });
      expect(_shows(tester, 'down'), 'n');

      // Find next's default is Down's now: its Reset says so.
      await tapIt(tester, find.byKey(const ValueKey('vim-reset-searchNext')));
      expect(_onRow('searchNext', "n is Down's"), findsOne);
      await tapIt(tester, find.byKey(const ValueKey('vim-reset-down')));
      expect(_shows(tester, 'down'), 'j');
      await tapIt(tester, find.byKey(const ValueKey('vim-reset-searchNext')));
      expect(_shows(tester, 'searchNext'), 'n');
      expect(vimBindings.value, isEmpty);
      expect(find.byKey(const ValueKey('vim-reset-down')), findsNothing);

      Button resetAll() => tester.widget<Button>(
        find.byKey(const ValueKey('vim-keys-reset-all')),
      );
      expect(resetAll().onPressed, isNull);
      await tapIt(tester, _cap('swap'));
      await vimType(tester, 'q');
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(resetAll().onPressed, isNotNull);
      await tapIt(tester, find.byKey(const ValueKey('vim-keys-reset-all')));
      await tapIt(tester, find.widgetWithText(Button, 'Reset all').last);
      expect(vimBindings.value, isEmpty);
      expect(_shows(tester, 'swap'), 'o');
      expect(resetAll().onPressed, isNull);
      d.dispose();
    });

    testWidgets('the enter and stop keys take one key at once, Control with '
        'a letter; the enter key no character', (tester) async {
      final d = await _page(tester);
      await tapIt(tester, _cap('enter'));
      await vimType(tester, 'j');
      expect(_onRow('enter', 'j would type in the message box'), findsOne);
      await tapIt(tester, _cap('enter'));
      await pressKey(tester, LogicalKeyboardKey.keyI, [ctrlKey]);
      expect(vimBindings.value['enter'], ['Ctrl+I']);
      expect(_shows(tester, 'enter'), '⌃I');
      expect(
        find.text('In the transcript, after ⌃I in the message box'),
        findsOne,
      );

      await tapIt(tester, _cap('stop'));
      await pressKey(tester, LogicalKeyboardKey.keyD, [ctrlKey]);
      expect(_onRow('stop', '⌃D: A text field keeps it'), findsOne);
      await tapIt(tester, _cap('stop'));
      await pressKey(tester, LogicalKeyboardKey.keyM, [ctrlKey]);
      expect(vimBindings.value['stop'], ['Ctrl+M']);
      expect(_shows(tester, 'stop'), '⌃M');
      expect(find.byKey(const ValueKey('vim-clear-stop')), findsNothing);
      d.dispose();
    });

    testWidgets("the page's Reset all takes the Vim keys back too", (
      tester,
    ) async {
      final d = await _page(tester);
      Button pageReset() => tester.widget<Button>(
        find.byKey(const ValueKey('shortcuts-reset-all')),
      );
      expect(pageReset().onPressed, isNull);
      await tapIt(tester, _cap('swap'));
      await vimType(tester, 'q');
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(pageReset().onPressed, isNotNull);
      await tapIt(tester, find.byKey(const ValueKey('shortcuts-reset-all')));
      await tapIt(tester, find.widgetWithText(Button, 'Reset all').last);
      expect(vimBindings.value, isEmpty);
      d.dispose();
    });
  });

  group('the search', () {
    testWidgets('finds a Vim keys row by its name, its keys as Vim writes '
        'them, and its keys in words; a row changed stays shown', (
      tester,
    ) async {
      final d = await _page(tester);
      Future<void> search(String q) async {
        await tester.enterText(
          find.byKey(const ValueKey('shortcuts-search')),
          q,
        );
        await tester.pumpAndSettle();
      }

      await search('gg');
      expect(_row('first'), findsOne);
      expect(_row('down'), findsNothing);
      await search('find next');
      expect(_row('searchNext'), findsOne);
      expect(_row('first'), findsNothing);
      await search('ctrl d');
      expect(_row('halfDown'), findsOne);
      await search('zz');
      expect(_row('scrollMiddle'), findsOne);
      await tapIt(tester, _cap('scrollMiddle'));
      await vimType(tester, 'zm');
      await tester.pumpAndSettle();
      expect(vimBindings.value['scrollMiddle'], ['z', 'm']);
      expect(_row('scrollMiddle'), findsOne, reason: 'worked on: kept');
      await search('zm');
      expect(_row('scrollMiddle'), findsOne);
      d.dispose();
    });
  });

  for (final width in [720.0, 1700.0]) {
    testWidgets('at ${width.round()} wide every Vim keys cap ends at the '
        "group's edge, a refused row's reason and a waiting row's words "
        'too', (tester) async {
      final d = await shortcutsPage(tester, size: Size(width, 8000));
      vimKeys.value = true;
      await tester.pumpAndSettle();
      expect(expectCapsAtEdge(tester), greaterThan(60));
      await tapIt(tester, _cap('appendAtEnd'));
      await vimType(tester, 'n');
      await tester.pump(vimSecondKeyWithin);
      await tester.pumpAndSettle();
      expect(_onRow('appendAtEnd', "n is Find next's"), findsOne);
      await tapIt(tester, _cap('insertAtStart'));
      await vimType(tester, 'g');
      expect(
        _onRow('insertAtStart', 'A second key, or a pause for g alone'),
        findsOne,
      );
      expect(expectCapsAtEdge(tester), greaterThan(60));
      expect(tester.takeException(), isNull);
      await pressKey(tester, LogicalKeyboardKey.escape);
      d.dispose();
    });
  }
}
