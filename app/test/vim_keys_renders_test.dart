// The Vim keys drawn at full size in the app (ADR 0157), wide and narrow,
// dark and light: the chat with the setting off, then on in Normal, with
// a count pending, Visual over several lines with its Reply and Side chat
// hints, Visual line, the Reply box `r` opens and the find bar `/` opens;
// and the setting's row in Settings › General with the group of its keys
// in Keyboard shortcuts, at rest, a row taking a second key, a row
// refusing a key and the fold keys' rows; and the cursor on a folded
// thought's header, then in its words after zo. Renders to look at
// (`make renders`).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/settings/settings_rows.dart';
import 'package:nushi/settings/shortcuts/shortcut_vim_row.dart'
    show vimSecondKeyWithin;
import 'package:nushi/transcript/vim/transcript_vim.dart';
import 'package:nushi/window/place.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'settings_harness.dart';
import 'transcript_vim_app.dart';

/// A question, a thought, a call and the answer: what the fold keys open.
final List<Item> _folds = [
  userSays('u', 'Which seeds go in first?'),
  Item(
    id: 'think',
    kind: ItemKind.ITEM_KIND_THOUGHT,
    text:
        'The frost dates decide it. Peas take the cold, so they go in '
        'first; spinach after them, kale once the soil warms.',
  ),
  Item(
    id: 'read',
    kind: ItemKind.ITEM_KIND_TOOL_CALL,
    toolKind: 'read',
    title: 'Read seeds.md',
    status: 'completed',
    text: 'Peas, then spinach, then kale.',
  ),
  agentSays('a', 'Peas go in first, then spinach.'),
];

void main() {
  setUpAll(loadFonts);
  rendersOnly();

  for (final size in [const Size(1700, 1000), const Size(720, 900)]) {
    final at = size.width.round();
    renderTest('render: the cursor on a folded thought, then in its words '
        'after zo, at $at', (tester) async {
      for (final brightness in renderThemes) {
        final theme = brightness.name;
        Future<void> shot(String name) =>
            render(tester, find.byType(NushiApp), 'vim_${name}_${at}_$theme');
        chatFolds.value = const {}; // the theme before opened it
        final (d, _) = await vimApp(
          tester,
          items: _folds,
          size: size,
          brightness: brightness,
        );
        await tester.tap(
          find.descendant(
            of: find.byType(Composer),
            matching: find.byType(TextField),
          ),
        );
        await tester.pump();
        await vimEsc(tester);
        await vimType(tester, 'kk');
        expect(vimOf(d).cursor!.entry, 'think');
        await shot('fold_closed');
        await vimType(tester, 'zo');
        await tester.pumpAndSettle();
        await vimType(tester, 'jw');
        await shot('fold_open');
        await closeView(tester, d);
      }
    }, variant: onMac);

    renderTest('render: the chat with the Vim keys off, then Normal, '
        'Visual, Visual line and Reply at $at', (tester) async {
      for (final brightness in renderThemes) {
        final theme = brightness.name;
        Future<void> shot(String name) =>
            render(tester, find.byType(NushiApp), 'vim_${name}_${at}_$theme');
        var (d, _) = await vimApp(
          tester,
          on: false,
          size: size,
          brightness: brightness,
        );
        await tester.tap(
          find.descendant(
            of: find.byType(Composer),
            matching: find.byType(TextField),
          ),
        );
        await tester.pump();
        await shot('off');
        await closeView(tester, d);

        (d, _) = await vimApp(
          tester,
          size: size,
          brightness: brightness,
          fork: true,
        );
        await tester.tap(
          find.descendant(
            of: find.byType(Composer),
            matching: find.byType(TextField),
          ),
        );
        await tester.pump();
        await vimEsc(tester);
        expect(vimOf(d).mode, VimMode.normal);
        await shot('normal');
        await vimType(tester, '12');
        expect(vimOf(d).pending, '12');
        await shot('count');
        await vimEsc(tester);
        await vimType(tester, 'wvjj');
        expect(vimOf(d).mode, VimMode.visual);
        await shot('visual');
        await vimEsc(tester);
        await vimType(tester, 'jVj');
        expect(vimOf(d).mode, VimMode.visualLine);
        await shot('visual_line');
        await vimType(tester, 'r');
        await tester.pumpAndSettle();
        expect(find.byType(ReplyBox), findsOne);
        await shot('reply');
        await vimEsc(tester);
        await tester.pumpAndSettle();
        expect(vimOf(d).mode, VimMode.normal);
        await vimType(tester, '/');
        await tester.pumpAndSettle();
        expect(vimOf(d).pending, '/');
        await shot('find');
        await closeView(tester, d);
      }
    }, variant: onMac);

    renderTest('render: the Vim keys row in Settings and its keys at $at', (
      tester,
    ) async {
      for (final brightness in renderThemes) {
        final theme = brightness.name;
        var d = await pumpSettingsApp(
          tester,
          settingsFake(),
          SettingsSection.general,
          size: size,
          brightness: brightness,
        );
        await render(
          tester,
          find.byType(NushiApp),
          'vim_settings_row_${at}_$theme',
        );
        await closeView(tester, d);

        vimKeys.value = true;
        d = await pumpSettingsApp(
          tester,
          settingsFake(),
          SettingsSection.shortcuts,
          size: size,
          brightness: brightness,
        );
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
          find.text('Vim mode'),
          300,
          scrollable: page,
        );
        // The group's title at the top of the view.
        await tester.ensureVisible(find.text('Vim mode'));
        await tester.pumpAndSettle();
        Future<void> shot(String name) => render(
          tester,
          find.byType(NushiApp),
          'vim_shortcuts_${name}_${at}_$theme',
        );
        await shot('rest');
        // A row taking two keys in turn, waiting for the second.
        await tester.tap(find.byKey(const ValueKey('vim-key-down')));
        await tester.pumpAndSettle();
        await vimType(tester, 'g');
        await shot('second');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        // A row refusing a key another binding has.
        await tester.tap(find.byKey(const ValueKey('vim-key-down')));
        await tester.pumpAndSettle();
        await vimType(tester, 'n');
        await tester.pump(vimSecondKeyWithin);
        await tester.pumpAndSettle();
        expect(find.text("n is Find next's"), findsOne);
        await shot('clash');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        // The fold keys' rows.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('vim-row-foldToggle')),
          300,
          scrollable: page,
        );
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const ValueKey('vim-row-foldOpen'))),
          alignment: .4,
        );
        await tester.pumpAndSettle();
        await shot('folds');
        // The group's end: the stop key and the keys that stay.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('shortcut-fixed-Let go of a pending key')),
          300,
          scrollable: page,
        );
        await tester.pumpAndSettle();
        await shot('end');
        vimKeys.value = false;
        await closeView(tester, d);
      }
    }, variant: onMac);
  }
}
