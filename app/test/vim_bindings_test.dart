import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/replies.dart' show ReplyBox;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/keys/vim_bindings.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';
import 'package:nushi/transcript/vim/transcript_vim_actions.dart';
import 'package:nushi/transcript/vim/transcript_vim_table.dart'
    show VimKeyTable;
import 'package:nushi/transcript/vim/transcript_vim_view.dart' show VimCue;

import 'harness.dart';
import 'transcript_vim_app.dart';

// The Vim keys' bindings as chosen (vim_bindings.dart, ADR 0157): the
// table a press reads, built again only when the choices change, the
// choices read tolerantly, and the changes Settings makes; then remapped
// keys driving the mode, a change reaching an open chat at once.

/// The app with the mode entered on [vimItems]' answer: a click on it,
/// then Esc. The cursor starts on the answer's first character.
Future<(Daemon, TranscriptVim)> _normal(WidgetTester tester) async {
  final (d, _) = await vimApp(tester);
  await tester.tap(
    find.textContaining('The cache'),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await vimEsc(tester);
  final vim = vimOf(d);
  expect(vim.mode, VimMode.normal);
  return (d, vim);
}

/// The text under the cursor, on to its entry's end.
String _at(WidgetTester tester, TranscriptVim vim) =>
    vimFrom(tester, vim.cursor!);

void main() {
  group('the table', () {
    test('with nothing chosen it is the defaults: Esc enters, Ctrl+C '
        'stops', () {
      expect(identical(vimKeyTable, VimKeyTable.defaults), isTrue);
      expect(vimEnterKey.trigger, LogicalKeyboardKey.escape);
      expect(
        (vimStopKey.trigger, vimStopKey.control),
        (LogicalKeyboardKey.keyC, true),
      );
      expect(vimStopKey.includeRepeats, isFalse);
    });

    test('is built once a change, read as often as wanted', () {
      chooseVimKeys('down', ['n']);
      final t = vimKeyTable;
      expect(identical(vimKeyTable, t), isTrue);
      expect(t.keysOf(VimAction.down, visual: false), 'n');
      chooseVimKeys('stop', ['Ctrl+J']);
      expect(identical(vimKeyTable, t), isFalse);
      expect(vimKeyTable.stop, 'Ctrl+J');
      expect(vimStopKey.trigger, LogicalKeyboardKey.keyJ);
    });

    test('malformed values, names this app does not know and keys it '
        "can't read are ignored, never a crash", () {
      vimBindings.readFrom({
        'vimBindings': {
          'down': ['n'],
          'up': 'k',
          'left': [1],
          'right': ['a', 'b', 'c'],
          'word': ['Ctrl+Shift+D'],
          'wordBack': ['ab'],
          'later': ['x'],
          'enter': ['q'],
          'stop': ['Esc'],
          7: ['y'],
        },
      });
      expect(vimBindings.value.keys, containsAll(['down', 'later']));
      final t = vimKeyTable;
      expect(t.keysOf(VimAction.down, visual: false), 'n');
      for (final (a, k) in [
        (VimAction.up, 'k'),
        (VimAction.left, 'h'),
        (VimAction.right, 'l'),
        (VimAction.word, 'w'),
        (VimAction.wordBack, 'b'),
      ]) {
        expect(t.keysOf(a, visual: false), k, reason: a.name);
      }
      expect((t.enter, t.stop), ('Esc', 'Ctrl+C'));
      expect(vimKeysChosen('up'), isFalse);
      expect(vimKeysOf('right'), ['l']);

      vimBindings.readFrom({'vimBindings': 5});
      expect(vimBindings.value, isEmpty);
      expect(identical(vimKeyTable, VimKeyTable.defaults), isTrue);
    });

    test('an enter key chosen as the stop key goes back to Esc', () {
      vimBindings.value = {
        'enter': ['Ctrl+J'],
        'stop': ['Ctrl+J'],
      };
      expect((vimKeyTable.enter, vimKeyTable.stop), ('Esc', 'Ctrl+J'));
    });
  });

  group('the changes', () {
    test("a default chosen (a row's Reset) takes the entry away; Reset "
        'all; a name this app does not know is kept', () {
      vimBindings.value = {
        'later': ['x'],
      };
      chooseVimKeys('down', ['n']);
      chooseVimKeys('first', ['z', 'g']);
      chooseVimKeys('word', const []);
      expect(vimBindings.value, {
        'later': ['x'],
        'down': ['n'],
        'first': ['z', 'g'],
        'word': <String>[],
      });
      expect(vimKeysOf('word'), isEmpty);
      expect(anyVimKeysChosen, isTrue);
      chooseVimKeys('down', ['j']);
      expect(vimBindings.value.containsKey('down'), isFalse);
      chooseVimKeys('first', ['g', 'g']);
      expect(vimKeysOf('first'), ['g', 'g']);
      resetAllVimKeys();
      expect(vimBindings.value, {
        'later': ['x'],
      });
      expect(anyVimKeysChosen, isFalse);
    });
  });

  group('remapped keys drive the mode', () {
    testWidgets('j moved to n, gg to zg: n goes down, j means nothing, zg '
        'goes to the first character, gg means nothing', (tester) async {
      vimBindings.value = {
        'down': ['n'],
        'searchNext': ['N', 'n'],
        'searchBack': ['N', 'N'],
        'first': ['z', 'g'],
      };
      final (d, vim) = await _normal(tester);
      expect(_at(tester, vim), startsWith('The cache'));
      await vimType(tester, 'n');
      expect(_at(tester, vim), startsWith('A second'));
      await vimType(tester, 'j');
      expect(_at(tester, vim), startsWith('A second'));
      expect(vim.hint, VimHint.nothing);
      await vimType(tester, '2n');
      expect(_at(tester, vim), startsWith('•\nsecond item'));
      await vimType(tester, 'z');
      expect(vim.pending, 'z');
      await vimType(tester, 'g');
      expect(_at(tester, vim), 'How warm is the cache?');
      await vimType(tester, 'jgg');
      expect(_at(tester, vim), 'How warm is the cache?');
      await vimType(tester, 'zz');
      expect(vim.pending, '', reason: 'zz still scrolls');
      await closeView(tester, d);
    }, variant: onMac);

    testWidgets('the pill writes a pending key as the page does: Control '
        'as the platform writes it, Space by name, and Find by its key', (
      tester,
    ) async {
      vimBindings.value = {
        'scrollMiddle': ['Ctrl+Z', 'z'],
        'scrollTop': [' ', 't'],
        'search': ['q'],
      };
      final (d, vim) = await _normal(tester);
      await vimType(tester, '2');
      await press(tester, LogicalKeyboardKey.keyZ, ctrl: true, settle: false);
      expect(vim.pending, '2⌃Z');
      await vimEsc(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.space, character: ' ');
      expect(vim.pending, 'Space');
      await vimEsc(tester);
      await vimType(tester, 'q');
      expect(vim.pending, 'q');
      await closeView(tester, d);
    }, variant: onMac);

    testWidgets('a change reaches a chat already in the mode at its next '
        'press', (tester) async {
      final (d, vim) = await _normal(tester);
      await vimType(tester, 'j');
      expect(_at(tester, vim), startsWith('A second'));
      vimBindings.value = {
        'down': ['n'],
        'searchNext': ['N', 'n'],
      };
      await tester.pump();
      await vimType(tester, 'n');
      expect(_at(tester, vim), startsWith('•\nfirst item'));
      await vimType(tester, 'j');
      expect(_at(tester, vim), startsWith('•\nfirst item'));
      resetAllVimKeys();
      await tester.pump();
      await vimType(tester, 'j');
      expect(_at(tester, vim), startsWith('•\nsecond item'));
      await closeView(tester, d);
    }, variant: onMac);

    testWidgets("Visual's Reply hint shows its key as bound, written as "
        'people read it, and follows a change while it shows', (tester) async {
      final (d, vim) = await _normal(tester);
      bool says(String text) => find
          .descendant(
            of: find.byType(VimCue),
            matching: find.text(text, findRichText: true),
          )
          .evaluate()
          .isNotEmpty;
      await vimType(tester, 'v');
      expect(says('r'), isTrue);
      vimBindings.value = {
        'reply': ['Ctrl+R'],
      };
      await tester.pump();
      expect(says('r'), isFalse);
      expect(says('⌃R'), isTrue);
      await press(tester, LogicalKeyboardKey.keyR, ctrl: true, settle: false);
      await tester.pumpAndSettle();
      expect(find.byType(ReplyBox), findsOne);
      expect(vim.mode, isNot(VimMode.off));
      await closeView(tester, d);
    }, variant: onMac);
  });
}
