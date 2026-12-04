// The Vim keys drawn at full size in the app (ADR 0157), wide and narrow,
// dark and light: the chat with the setting off, then on in Normal,
// Visual over several lines, Visual line and the Reply box `r` opens;
// and the setting's row in Settings › General with the group of its keys
// in Keyboard shortcuts. Renders to look at (`make renders`).
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/main.dart';
import 'package:nushi/place.dart';
import 'package:nushi/replies.dart';
import 'package:nushi/settings.dart';
import 'package:nushi/settings_rows.dart';
import 'package:nushi/transcript_vim.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'settings_harness.dart';
import 'transcript_vim_app.dart';

void main() {
  setUpAll(loadFonts);
  rendersOnly();

  for (final size in [const Size(1700, 1000), const Size(720, 900)]) {
    final at = size.width.round();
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

        (d, _) = await vimApp(tester, size: size, brightness: brightness);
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
          find.text('Back to the message box'),
          300,
          scrollable: page,
        );
        await tester.pumpAndSettle();
        await render(
          tester,
          find.byType(NushiApp),
          'vim_shortcuts_${at}_$theme',
        );
        vimKeys.value = false;
        await closeView(tester, d);
      }
    }, variant: onMac);
  }
}
