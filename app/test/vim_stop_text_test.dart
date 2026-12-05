import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/actions/acts.dart';
import 'package:nushi/actions/palette.dart';
import 'package:nushi/chats/rewind_picker.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/key_choice.dart';
import 'package:nushi/keys/key_rules.dart';
import 'package:nushi/settings/settings.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_app.dart';

// Stop's and Rewind's keys in words follow the Vim keys setting as it is
// when they show (vim_chat_keys.dart, ADR 0157): Esc and Esc Esc with it
// off; with it on ⌃C (Ctrl+C on Linux) for Stop and none for Rewind.

/// [text] anywhere, as the open menu draws it.
Finder _inMenu(String text) => find.text(text, findRichText: true);

/// [text] in the palette.
Finder _inPalette(String text) => find.descendant(
  of: find.byType(Palette),
  matching: find.text(text, findRichText: true),
);

/// The chat's menu opened, then closed once [check] has looked.
Future<void> _chatMenu(WidgetTester tester, void Function() check) async {
  await tester.tap(find.byTooltip('Chat menu'));
  await tester.pumpAndSettle();
  check();
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

/// The palette opened on [query], then closed once [check] has looked.
Future<void> _palette(
  WidgetTester tester,
  String query,
  void Function() check,
) async {
  await press(tester, LogicalKeyboardKey.keyK, cmd: true);
  await tester.enterText(
    find.descendant(of: find.byType(Palette), matching: find.byType(TextField)),
    query,
  );
  await tester.pump();
  check();
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadFonts);

  for (final on in [false, true]) {
    testWidgets("the chat menu's Stop, the palette's and Stop's tooltip "
        'show the key that stops, the setting turned ${on ? 'on' : 'off'} '
        'once the chat shows', (tester) async {
      final (d, _) = await vimApp(tester, on: !on, busy: true);
      vimKeys.value = on;
      await tester.pumpAndSettle();
      final key = switch ((on, defaultTargetPlatform)) {
        (false, _) => 'Esc',
        (true, TargetPlatform.linux) => 'Ctrl+C',
        (true, _) => '⌃C',
      };
      await _chatMenu(tester, () {
        expect(_inMenu('Stop'), findsOne);
        expect(_inMenu(key), findsOne);
      });
      await _palette(tester, 'Stop', () => expect(_inPalette(key), findsOne));
      expect(find.byTooltip(withKey('Stop', key)), findsOne);
      await closeView(tester, d);
    }, variant: macAndLinux);
  }

  testWidgets('with the setting on Rewind stays in the palette, with no '
      'key, and opens the picker', (tester) async {
    final (d, _) = await vimApp(
      tester,
      rewind: true,
      items: [
        userSays('u', 'How warm is the cache?')..rewindable = true,
        agentSays('a', vimAnswer),
      ],
    );
    await press(tester, LogicalKeyboardKey.keyK, cmd: true);
    await tester.enterText(
      find.descendant(
        of: find.byType(Palette),
        matching: find.byType(TextField),
      ),
      'Rewind',
    );
    await tester.pump();
    expect(_inPalette('Rewind…'), findsOne);
    expect(_inPalette('Esc Esc'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(RewindPicker), findsOne);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await closeView(tester, d);
  }, variant: onMac);

  test('a binding chosen as ⌃C with the setting off goes as the setting '
      'turns on, and comes back as it turns off, at once', () {
    const ctrlC = SingleActivator(LogicalKeyboardKey.keyC, control: true);
    chooseKey(pinKey, ctrlC);
    expect(sameKey(effectiveKey('pin', pinKey.standard)!, ctrlC), isTrue);

    vimKeys.value = true;
    final now = resolved('pin');
    expect(sameKey(now.key!, pinKey.standard), isTrue);
    expect(now.issue, "Your ⌃C isn't used: ⌃C stops a turn");

    vimKeys.value = false;
    expect(sameKey(resolved('pin').key!, ctrlC), isTrue);
    expect(resolved('pin').issue, isNull);
  });

  test("Stop's and Rewind's words and the fixed keys: Esc's Stop and Rewind "
      "with the setting off; with it on, Stop's ⌃C, which a binding can't "
      'take, and no Rewind', () {
    expect(Act.stop.shortcut, 'Esc');
    expect(Act.rewind.shortcut, 'Esc Esc');
    expect([for (final f in fixedKeys()) f.shown].take(2), ['Esc', 'Esc Esc']);
    expect(
      refusal(const SingleActivator(LogicalKeyboardKey.keyC, control: true)),
      isNull,
    );

    vimKeys.value = true;
    expect(Act.stop.shortcut, '⌃C');
    expect(Act.rewind.shortcut, isNull);
    final stop = fixedKeys().first;
    expect((stop.label, stop.shown), ('Stop', '⌃C'));
    expect(fixedKeys().where((f) => f.label == 'Rewind'), isEmpty);
    expect(
      refusal(const SingleActivator(LogicalKeyboardKey.keyC, control: true)),
      '⌃C stops a turn',
    );
  });
}
