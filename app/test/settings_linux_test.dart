import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/native/native.dart';
import 'package:nushi/native/window_drag_linux.dart';
import 'package:nushi/settings/fonts_linux.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/window/place.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'settings_harness.dart';

// Settings in Linux's words and with its fonts (ADR 0104), as a Linux
// machine shows them: its conventions, window and platform together.

void _onLinux() => native
  ..conventions = linuxConventions
  ..window = const LinuxWindow()
  ..fonts = LinuxFonts(
    run: (_, _) async => ProcessResult(
      1,
      0,
      'DejaVu Sans Mono,DejaVu Sans Mono Book\nLiberation Mono\n'
          'JetBrains Mono\nAdwaita Mono\n',
      '',
    ),
  );

void main() {
  setUpAll(loadFonts);

  for (final width in [1700.0, 720.0]) {
    testWidgets('Notifications say the app icon’s badge and this computer, '
        '${width.toInt()} wide', (tester) async {
      _onLinux();
      final d = await FakeDaemon([]).connect(tester);
      await pumpSettings(
        tester,
        d,
        SettingsSection.general,
        size: Size(width, 1100),
      );
      await tester.scrollUntilVisible(
        find.text('App icon badge'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('Dock badge'), findsNothing);
      // The badge in Linux's words, and no word of a Mac anywhere.
      expect(find.text('Only for chats you aren’t looking at.'), findsOne);
      expect(find.textContaining('Mac'), findsNothing);
      expectTextInside(tester, width);
      await render(
        tester,
        find.byType(MaterialApp),
        'linux_settings_notifications_${width.toInt()}',
      );
      d.dispose();
    }, variant: onLinux);

    testWidgets('Terminal offers fontconfig’s monospaced families, '
        '${width.toInt()} wide', (tester) async {
      _onLinux();
      final d = await FakeDaemon([]).connect(tester);
      await pumpSettings(
        tester,
        d,
        SettingsSection.terminal,
        size: Size(width, 1100),
      );
      await tester.tap(find.text(NushiTheme.codeFont).first);
      await tester.pumpAndSettle();
      for (final f in ['Adwaita Mono', 'DejaVu Sans Mono', 'Liberation Mono']) {
        expect(find.text(f, findRichText: true), findsOne, reason: f);
      }
      expectTextInside(tester, width);
      await render(
        tester,
        find.byType(MaterialApp),
        'linux_settings_terminal_${width.toInt()}',
      );
      d.dispose();
    }, variant: onLinux);
  }
}
