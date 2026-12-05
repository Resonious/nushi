import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/actions/acts.dart' show pinKey;
import 'package:nushi/flutter_ui.dart' show SingleActivator;
import 'package:nushi/keys/key_choice.dart';
import 'package:nushi/keys/key_rules.dart';
import 'package:nushi/keys/vim_bindings.dart';
import 'package:nushi/keys/vim_key_rules.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/native/native.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/vim/transcript_vim_actions.dart';

// Which keys a Vim keys binding may have (vim_key_rules.dart, ADR 0157):
// the clashes inside a mode refused with their reason, the kinds of key
// each binding takes, and the keys the app keeps; and the other way, the
// keys the Vim keys hold that the app's own rows refuse (key_rules.dart).

void main() {
  setUp(() => vimKeys.value = true);

  group('clashes inside the mode', () {
    test('the same keys twice, by mode: Visual and Normal apart', () {
      expect(vimRefusal('down', ['k']), "k is Up's");
      expect(vimRefusal('down', ['g', 'g']), "gg is First character's");
      expect(vimRefusal('reply', ['y']), "y is Copy's");
      expect(vimRefusal('insert', ['o']), isNull, reason: 'o is Visual’s');
      expect(vimRefusal('yank', ['Y']), isNull, reason: 'Y is Normal’s');
      expect(vimRefusal('down', ['j']), isNull, reason: 'its own');
    });

    test("a one-key binding that is another's first key, and two keys "
        "that begin with another's one", () {
      expect(vimRefusal('left', ['g']), "g begins End of the word before's ge");
      expect(vimRefusal('left', ['z']), "z begins The line to the middle's zz");
      expect(
        vimRefusal('first', ['j', 'x']),
        "j is Down's, so it can't begin two keys",
      );
      expect(vimRefusal('first', ['q', 'q']), isNull);
      expect(vimRefusal('first', ['z', 'g']), isNull);
    });

    test('they follow the keys chosen: a default taken back once another '
        'has it is refused too', () {
      chooseVimKeys('down', ['n']);
      chooseVimKeys('searchNext', const []);
      expect(vimRefusal('up', ['n']), "n is Down's");
      expect(vimRefusal('searchNext', ['n']), "n is Down's");
      chooseVimKeys('up', ['j']);
      expect(vimRefusal('down', ['j']), "j is Up's");
    });
  });

  group('the kinds of key', () {
    test('a digit that starts a count, Esc, and the stop key are no '
        "action's", () {
      expect(vimRefusal('down', ['5']), '5: 1 to 9 start a count');
      expect(vimRefusal('first', ['g', '5']), isNull);
      expect(vimRefusal('down', ['0']), "0 is Line start's");
      expect(
        vimRefusal('down', ['Esc']),
        'Esc lets go of a key pressed before',
      );
      expect(vimRefusal('escape', ['Esc']), isNull);
      expect(vimRefusal('halfDown', ['Ctrl+C']), '⌃C stops the turn');
      chooseVimKeys('stop', ['Ctrl+X']);
      expect(vimRefusal('halfDown', ['Ctrl+C']), isNull);
      expect(vimRefusal('halfDown', ['Ctrl+X']), '⌃X stops the turn');
    });

    test('the enter key types no character, nor is a key a text field or '
        'the stop key has', () {
      expect(vimRefusal('enter', ['j']), 'j would type in the message box');
      expect(vimRefusal('enter', ['Ctrl+K']), '⌃K: A text field keeps it');
      expect(vimRefusal('enter', ['Ctrl+C']), '⌃C stops a turn');
      expect(vimRefusal('enter', ['Ctrl+J']), isNull);
      expect(vimRefusal('enter', ['Esc']), isNull);
    });

    test('the stop key is Control with a letter no action and not the '
        'enter key has', () {
      expect(vimRefusal('stop', ['x']), 'x: hold Control with a letter');
      expect(vimRefusal('stop', ['Esc']), 'Esc: hold Control with a letter');
      expect(vimRefusal('stop', ['Ctrl+U']), "⌃U is Half a view up's");
      expect(vimRefusal('stop', ['Ctrl+D']), '⌃D: A text field keeps it');
      expect(vimRefusal('stop', ['Ctrl+G']), "⌃G is Go to line's");
      expect(vimRefusal('stop', ['Ctrl+X']), isNull);
      chooseVimKeys('enter', ['Ctrl+J']);
      expect(vimRefusal('stop', ['Ctrl+J']), '⌃J starts Normal mode');
    });
  });

  group('the keys the app keeps', () {
    test('on the Mac the mode takes Control with any letter it binds', () {
      expect(vimRefusal('down', ['Ctrl+A']), isNull);
      expect(vimRefusal('down', ['Ctrl+F']), "⌃F is A view down's");
    });

    test('where Control is the command key, an action is refused the ones '
        'the app or a text field keeps, Ctrl+F (Find) among them', () {
      native.conventions = linuxConventions;
      expect(vimRefusal('down', ['Ctrl+A']), 'Ctrl+A: A text field keeps it');
      expect(vimRefusal('down', ['Ctrl+F']), startsWith('Ctrl+F is '));
      // Ctrl+B means nothing in the transcript there: free to bind.
      expect(vimRefusal('down', ['Ctrl+B']), isNull);
      expect(vimRefusal('stop', ['Ctrl+F']), startsWith('Ctrl+F is '));
      expect(vimRefusal('halfDown', ['Ctrl+D']), isNull, reason: 'its own');
      expect(vimRefusal('down', ['Ctrl+J']), "Ctrl+J is Jira's");
      expect(vimRefusal('down', ['Ctrl+E']), isNull);
    });
  });

  group('choices saved by hand', () {
    test('Esc on an action whose default it is not, or as a second key, '
        'is not used: the default stays, and the row says why', () {
      vimBindings.value = {
        'left': ['Esc'],
        'first': ['g', 'Esc'],
      };
      expect(vimKeyTable.single('Esc', visual: true), VimAction.escape);
      expect(vimKeyTable.single('h', visual: false), VimAction.left);
      expect(vimWorkingKeys('left'), ['h']);
      expect(vimWorkingKeys('first'), ['g', 'g']);
      const why = 'Esc lets go of a key pressed before';
      expect(vimUnusedChoice('left'), "Your Esc isn't used: $why");
      expect(vimUnusedChoice('first'), "Your g Esc isn't used: $why");
      expect(vimUnusedChoice('escape'), isNull);
      expect(vimRefusal('escape', ['g', 'Esc']), why);
    });

    test('where Control is the command key, a Control key the app keeps is '
        'not used: the row shows no key and says why', () {
      native.conventions = linuxConventions;
      vimBindings.value = {
        'down': ['Ctrl+F'],
      };
      expect(vimWorkingKeys('down'), isEmpty);
      expect(vimUnusedChoice('down'), startsWith("Your Ctrl+F isn't used: "));
      expect(vimWorkingKeys('halfDown'), ['Ctrl+D'], reason: 'its own');
    });
  });

  group('chosen and default keys settled', () {
    test('a later default that is a key chosen for another: the choice '
        "keeps it, and the default's row says it isn't used", () {
      vimBindings.value = {
        'reply': ['o'],
      };
      expect(vimKeyTable.single('o', visual: true), VimAction.reply);
      expect(vimUnusedChoice('reply'), isNull);
      expect(vimWorkingKeys('swap'), isEmpty);
      expect(vimUnusedChoice('swap'), "Not used: o is Reply's");
    });

    test('a saved key that is its own default is no choice: no Reset', () {
      vimBindings.value = {
        'down': ['j'],
      };
      expect(vimKeysChosen('down'), isFalse);
      expect(anyVimKeysChosen, isFalse);
      expect(vimUnusedChoice('down'), isNull);
    });
  });

  group("the app's rows", () {
    const ctrlJ = SingleActivator(LogicalKeyboardKey.keyJ, control: true);
    const ctrlE = SingleActivator(LogicalKeyboardKey.keyE, control: true);

    test('refuse a chosen enter key, and a saved choice of it goes unused; '
        'with the setting off, or the enter key on Esc, it is free', () {
      expect(refusal(ctrlJ, own: pinKey), isNull);
      chooseKey(pinKey, ctrlJ);
      chooseVimKeys('enter', ['Ctrl+J']);
      expect(refusal(ctrlJ, own: pinKey), '⌃J starts Normal mode');
      expect(
        resolved('pin').issue,
        "Your ⌃J isn't used: ⌃J starts Normal mode",
      );
      vimKeys.value = false;
      expect(refusal(ctrlJ, own: pinKey), isNull);
      expect(sameKey(resolved('pin').key!, ctrlJ), isTrue);
      vimKeys.value = true;
      chooseVimKeys('enter', ['Esc']);
      expect(refusal(ctrlJ, own: pinKey), isNull);
    });

    test("where Control is the command key, refuse an action's Control "
        'and a letter; on the Mac those are the mode’s alone', () {
      chooseVimKeys('wordEnd', ['Ctrl+J']);
      expect(refusal(ctrlJ, own: pinKey), isNull);
      native.conventions = linuxConventions;
      chooseVimKeys('wordEnd', ['Ctrl+E']);
      expect(refusal(ctrlE, own: pinKey), "Ctrl+E is Vim mode's Word end");
    });
  });
}
