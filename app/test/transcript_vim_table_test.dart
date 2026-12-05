import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/transcript/vim/transcript_vim_actions.dart';
import 'package:nushi/transcript/vim/transcript_vim_table.dart';

/// [keys] read in turn, each a token typing itself: what each read gave,
/// as `wait`, `unknown`, `dropped` or the action with its count and
/// character.
List<String> _read(
  List<String> keys, {
  bool visual = false,
  VimKeyTable? table,
  VimReader? reader,
}) {
  final r = reader ?? VimReader();
  return [
    for (final k in keys)
      switch (r.read(table ?? VimKeyTable.defaults, (
        key: k,
        char: k.length == 1 ? k : null,
      ), visual: visual)) {
        VimWaits() => 'wait',
        VimUnknown() => 'unknown',
        VimDropped() => 'dropped',
        VimRun(:final action, :final count, :final char) =>
          '${action.name}${count == null ? '' : ' $count'}'
              '${char == null ? '' : ' $char'}',
      },
  ];
}

void main() {
  group('the default keys', () {
    test('a key acts alone, by mode: i and a leave in Normal and start a '
        'text object in Visual; y begins yy in Normal and copies in '
        'Visual', () {
      expect(_read(['j', 'i', 'a', 'A', 'v', 'Esc']), [
        'down',
        'insert',
        'append',
        'appendAtEnd',
        'visual',
        'escape',
      ]);
      expect(_read(['y', 'y', 'Y']), ['wait', 'yankLine', 'yankLineShort']);
      expect(_read(['y', 'o', 'r', 's'], visual: true), [
        'yank',
        'swap',
        'reply',
        'side',
      ]);
      expect(_read(['o', 'r', 's']), ['unknown', 'unknown', 'unknown']);
    });

    test('the arrows move in both modes; the command key with C copies '
        'in Visual only', () {
      expect(_read(['Left', 'Down', 'Copy']), ['left', 'down', 'unknown']);
      expect(_read(['Up', 'Copy'], visual: true), ['up', 'yank']);
    });

    test('the view keys: H M L, then z with z, t or b; counted', () {
      expect(_read(['H', 'M', 'L']), ['viewTop', 'viewMiddle', 'viewBottom']);
      expect(_read(['z', 'z', 'z', 't', 'z', 'b', 'z', 'q']), [
        'wait',
        'scrollMiddle',
        'wait',
        'scrollTop',
        'wait',
        'scrollBottom',
        'wait',
        'unknown',
      ]);
      expect(_read(['2', 'H'], visual: true), ['wait', 'viewTop 2']);
    });

    test('the fold keys: z with o, c or a, and Enter, in Normal alone; '
        'in Visual they mean nothing', () {
      expect(_read(['z', 'o', 'z', 'c', 'z', 'a', 'Enter']), [
        'wait',
        'foldOpen',
        'wait',
        'foldClose',
        'wait',
        'foldToggle',
        'foldToggle',
      ]);
      expect(_read(['z', 'o', 'z', 'c', 'z', 'a', 'Enter'], visual: true), [
        'wait',
        'unknown',
        'wait',
        'unknown',
        'wait',
        'unknown',
        'unknown',
      ]);
    });

    test('Enter stays Toggle fold when that has no key, and when its keys '
        'move', () {
      for (final chosen in [
        {VimAction.foldToggle: <String>[]},
        {
          VimAction.foldToggle: ['z', 'x'],
        },
      ]) {
        expect(_read(['Enter'], table: VimKeyTable.of(chosen)), ['foldToggle']);
      }
    });

    test('the search keys: / n N *, counted', () {
      expect(_read(['/', 'n', 'N', '*']), [
        'search',
        'searchNext',
        'searchBack',
        'searchWord',
      ]);
      expect(_read(['3', 'n'], visual: true), ['wait', 'searchNext 3']);
    });

    test('Ctrl+F and Ctrl+B page on the Mac alone, where Control is not '
        'the command key; PageDown and PageUp page everywhere', () {
      final mac = VimKeyTable.of(const {}, command: CommandKey.meta);
      final control = VimKeyTable.of(const {}, command: CommandKey.control);
      for (final visual in [false, true]) {
        expect(_read(['Ctrl+F', 'Ctrl+B'], visual: visual, table: mac), [
          'pageDown',
          'pageUp',
        ]);
        expect(_read(['Ctrl+F', 'Ctrl+B'], visual: visual, table: control), [
          'unknown',
          'unknown',
        ]);
        for (final t in [mac, control]) {
          expect(_read(['PageDown', 'PageUp'], visual: visual, table: t), [
            'pageDown',
            'pageUp',
          ]);
        }
      }
      expect(mac.binds('Ctrl+F'), isTrue);
      expect(control.binds('Ctrl+F'), isFalse);
      expect(control.binds('Ctrl+B'), isFalse);
      expect(VimAction.pageDown.defaultsWith(CommandKey.control), isEmpty);
      expect(VimAction.pageDown.defaultsWith(CommandKey.meta), ['Ctrl+F']);
    });

    test('Control with a letter is bound by name; binds says which keys '
        'begin a binding', () {
      expect(_read(['Ctrl+D', 'Ctrl+U']), ['halfDown', 'halfUp']);
      final t = VimKeyTable.defaults;
      expect(
        [
          for (final k in ['Ctrl+D', 'g', 'Copy', 'Ctrl+W', 'x']) t.binds(k),
        ],
        [true, true, true, false, false],
      );
    });
  });

  group('counts', () {
    test('digits before a motion count it; 0 alone is the line start and '
        'goes on with a count', () {
      expect(_read(['3', 'j']), ['wait', 'down 3']);
      expect(_read(['1', '0', 'w']), ['wait', 'wait', 'word 10']);
      expect(_read(['0', 'w']), ['lineStart', 'word']);
    });

    test('a count stops at four digits, and Esc lets it go', () {
      expect(_read(['1', '2', '3', '4', '5', 'j']).last, 'down 1234');
      expect(_read(['4', 'Esc', 'j']), ['wait', 'dropped', 'down']);
    });

    test('a count goes before a two-key binding and an action that '
        'takes a character', () {
      expect(_read(['3', 'g', 'e']), ['wait', 'wait', 'wordEndBack 3']);
      expect(_read(['2', 't', ',']), ['wait', 'wait', 'tillForward 2 ,']);
    });

    test('pending says what is pending: the count and the keys', () {
      final r = VimReader();
      final shown = <String>[];
      for (final k in ['1', '2', 'g', 'e', '3', 'f', 'x']) {
        _read([k], reader: r);
        shown.add('${r.pending.count}${r.pending.keys.join('|')}');
      }
      expect(shown, ['1', '12', '12g', '', '3', '3f', '']);
      expect(r.idle, isTrue);
    });
  });

  group('two keys and characters', () {
    test('gg, ge and gE; another key after g means nothing, and Esc lets '
        'g go', () {
      expect(_read(['g', 'g', 'g', 'E']), [
        'wait',
        'first',
        'wait',
        'bigWordEndBack',
      ]);
      expect(_read(['g', 'x', 'j']), ['wait', 'unknown', 'down']);
      expect(_read(['g', 'Esc', 'Esc']), ['wait', 'dropped', 'escape']);
    });

    test('f t F T and the text objects read the next key as a character, '
        'a digit too; Esc lets go, and a key that types none means '
        'nothing', () {
      expect(_read(['f', '3']), ['wait', 'findForward 3']);
      expect(_read(['F', 'Esc']), ['wait', 'dropped']);
      expect(_read(['T', 'Left']), ['wait', 'unknown']);
      expect(_read(['i', '(', 'a', 'W'], visual: true), [
        'wait',
        'inner (',
        'wait',
        'around W',
      ]);
    });

    test('held, a key that repeats does it again, only with nothing '
        'pending', () {
      final r = VimReader();
      final t = VimKeyTable.defaults;
      expect(r.held(t, 'j', visual: false), VimAction.down);
      expect(r.held(t, 'v', visual: false), isNull);
      _read(['3'], reader: r);
      expect(r.held(t, 'j', visual: false), isNull);
    });
  });

  group('chosen keys', () {
    test('take an action’s place, two-key ones too; its old key means '
        'nothing then', () {
      final t = VimKeyTable.of({
        VimAction.down: ['n'],
        VimAction.first: ['x', 'x'],
        VimAction.findForward: ['Ctrl+G'],
      });
      expect(_read(['n', 'j', 'x', 'x', 'g', 'g'], table: t), [
        'down',
        'unknown',
        'wait',
        'first',
        'wait',
        'unknown',
      ]);
      expect(_read(['2', 'Ctrl+G', 'q'], table: t), [
        'wait',
        'wait',
        'findForward 2 q',
      ]);
      expect(t.binds('Ctrl+G'), isTrue);
    });

    test('Control and a letter as a second key is bound too', () {
      final t = VimKeyTable.of({
        VimAction.first: ['g', 'Ctrl+E'],
      });
      expect(t.binds('Ctrl+E'), isTrue);
      expect(_read(['g', 'Ctrl+E'], table: t), ['wait', 'first']);
    });

    test('a chosen key beats a default, as ADR 0146 settles the app’s '
        'keys; of two chosen, the earlier action keeps its keys; a digit, '
        'more than two keys and an empty key are left out, never a crash', () {
      final t = VimKeyTable.of({
        VimAction.up: ['j'],
        VimAction.left: ['5'],
        VimAction.right: ['a', 'b', 'c'],
        VimAction.word: [],
        VimAction.wordBack: [''],
      });
      expect(_read(['j', 'k', 'h', 'l', 'w', 'b'], table: t), [
        'up',
        'unknown',
        'unknown',
        'unknown',
        'unknown',
        'unknown',
      ]);
      expect(_read(['5', 'j'], table: t), ['wait', 'up 5']);
      expect(_read(['Left', 'Right'], table: t), ['left', 'right']);
      final both = VimKeyTable.of({
        VimAction.up: ['x'],
        VimAction.down: ['x'],
      });
      expect(_read(['x', 'k', 'j'], table: both), [
        'down',
        'unknown',
        'unknown',
      ]);
    });

    test('a one-key binding that is a two-key one’s first key takes it '
        'first, by the actions’ order', () {
      final t = VimKeyTable.of({
        VimAction.left: ['g'],
      });
      expect(_read(['g', 'e'], table: t), ['left', 'wordEnd']);
    });

    test('the chat keys are Esc and Ctrl+C unless given; a binding with '
        'the stop key in it is left out, so the mode passes it on', () {
      expect(
        (VimKeyTable.defaults.enter, VimKeyTable.defaults.stop),
        ('Esc', 'Ctrl+C'),
      );
      final t = VimKeyTable.of(
        {
          VimAction.left: ['Ctrl+J'],
          VimAction.right: ['g', 'Ctrl+J'],
          VimAction.halfDown: ['Ctrl+C'],
        },
        stop: 'Ctrl+J',
        enter: 'Ctrl+K',
      );
      expect((t.enter, t.stop), ('Ctrl+K', 'Ctrl+J'));
      expect(t.binds('Ctrl+J'), isFalse);
      expect(_read(['Ctrl+C', 'h', 'l'], table: t), [
        'halfDown',
        'unknown',
        'unknown',
      ]);
      expect(_read(['g', 'g'], table: t), ['wait', 'first']);
    });

    test('meets: two actions share keys only where one works in a mode '
        'the other does too', () {
      expect(VimAction.insert.meets(VimAction.inner), isFalse);
      expect(VimAction.yank.meets(VimAction.yankLine), isFalse);
      expect(VimAction.down.meets(VimAction.inner), isTrue);
      expect(VimAction.reply.meets(VimAction.swap), isTrue);
    });

    test('keysOf writes an action’s keys as placed, by mode; none for one '
        'left out or not of that mode', () {
      final t = VimKeyTable.of({
        VimAction.reply: ['x', 'r'],
        VimAction.side: ['y'],
      });
      expect(t.keysOf(VimAction.reply, visual: true), 'xr');
      expect(t.keysOf(VimAction.reply, visual: false), isNull);
      expect(t.keysOf(VimAction.side, visual: true), 'y', reason: 'chosen');
      expect(t.keysOf(VimAction.yank, visual: true), isNull, reason: 'side');
      expect(t.keysOf(VimAction.first, visual: false), 'gg');
      expect(t.keysOf(VimAction.halfDown, visual: true), 'Ctrl+D');
      expect(VimKeyTable.defaults.keysOf(VimAction.side, visual: true), 's');
    });
  });
}
