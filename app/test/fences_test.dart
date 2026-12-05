import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/composer/fences.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/settings/settings.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// The box keeps a code block whole as fenced text goes into it: a paste
// into a block, or a fence typed to end one, lengthens that block's own
// fences (keptFences), in one edit. `|` marks the caret.

TextEditingValue _value(String marked) {
  final caret = marked.indexOf('|');
  return TextEditingValue(
    text: marked.replaceFirst('|', ''),
    selection: TextSelection.collapsed(offset: caret),
  );
}

String _marked(TextEditingValue v) =>
    v.text.replaceRange(v.selection.start, v.selection.start, '|');

/// [put] typed or pasted at the caret of [before], as the field makes the
/// edit, then kept: what the box then holds, or null when it's left alone.
String? _kept(String before, String put) {
  final old = _value(before);
  final at = old.selection.start;
  final now = TextEditingValue(
    text: old.text.replaceRange(at, at, put),
    selection: TextSelection.collapsed(offset: at + put.length),
  );
  final kept = keptFences(old, now);
  return kept == null ? null : _marked(kept);
}

/// A reply with a block of its own, as copied from a transcript.
const _reply = 'The oven:\n```go\nbake()\n```\nThen cool.';

void main() {
  setUpAll(loadFonts);

  group('a paste into a block', () {
    test('lengthens both its fences, the caret after the paste', () {
      expect(_kept('Why?\n```\n|\n```', _reply), 'Why?\n````\n$_reply|\n````');
    });

    test('lengthens the opening fence of a block not closed yet', () {
      expect(_kept('```\n|', '$_reply\n'), '````\n$_reply\n|');
    });

    test('with an inner block without a language too', () {
      expect(
        _kept('```\n|\n```', 'flour\n```\n500g\n```\n'),
        '````\nflour\n```\n500g\n```\n|\n````',
      );
    });

    test('one longer than a line of four backticks in it', () {
      expect(
        _kept('```\n|\n```', 'A fence:\n````'),
        '`````\nA fence:\n````|\n`````',
      );
    });

    test('in tildes, only for tildes', () {
      expect(_kept('~~~\n|\n~~~', _reply), isNull);
      expect(
        _kept('~~~\n|\n~~~', 'trays\n~~~yaml\nn: 4\n~~~'),
        '~~~~\ntrays\n~~~yaml\nn: 4\n~~~|\n~~~~',
      );
    });

    test("keeps the fence's language and indent, in a list", () {
      expect(
        _kept('1. Mix:\n   ```md\n   |\n   ```', '```go\nmix()\n```'),
        '1. Mix:\n   ````md\n   ```go\nmix()\n```|\n   ````',
      );
    });

    test('leaves the box alone otherwise', () {
      // Outside a block.
      expect(_kept('Look: |', _reply), isNull);
      expect(_kept('```\na\n```\n|', _reply), isNull);
      // No fence in what's pasted, or one too short to close the block.
      expect(_kept('```\n|\n```', 'plain `code` here'), isNull);
      expect(_kept('````\n|\n````', _reply), isNull);
    });
  });

  group('a fence typed', () {
    test('to end a block holding one with a language lengthens both', () {
      expect(
        _kept('Why?\n```\n$_reply\n``|', '`'),
        'Why?\n````\n$_reply\n````|',
      );
    });

    test('to start such a block, above it, lengthens both', () {
      expect(_kept('``|\n$_reply\n```', '`'), '````|\n$_reply\n````');
    });

    test('too short to end a longer block takes its length', () {
      expect(_kept('````\n$_reply\n``|', '`'), '````\n$_reply\n````|');
      expect(
        _kept('````\nflour\n```\n500g\n```\n``|', '`'),
        '````\nflour\n```\n500g\n```\n````|',
      );
    });

    test('that ends an inner block, or a block as written, is left', () {
      // It closes the block inside.
      expect(_kept('````\n```go\nbake()\n``|', '`'), isNull);
      // A longer block closed further down.
      expect(_kept('````\nx\n``|\n````', '`'), isNull);
      // A plain block.
      expect(_kept('```\nx\n``|', '`'), isNull);
      expect(_kept('``|', '`'), isNull);
      // A fourth backtick, or one in prose.
      expect(_kept('```\n$_reply\n```|', '`'), isNull);
      expect(_kept('see ``|', '`'), isNull);
    });
  });

  test('while an input method composes, the box is left alone', () {
    final old = _value('```\n|\n```');
    const now = TextEditingValue(
      text: '```\n$_reply\n```',
      selection: TextSelection.collapsed(offset: 4 + _reply.length),
      composing: TextRange(start: 4, end: 6),
    );
    expect(keptFences(old, now), isNull);
  });

  test('a command is left alone', () {
    final keeper = FenceKeeper(isCommand: (t) => t.startsWith('!'));
    final old = _value('!cat <<EOF\n```\n|\n```');
    const now = TextEditingValue(
      text: '!cat <<EOF\n```\n$_reply\n```',
      selection: TextSelection.collapsed(offset: 15 + _reply.length),
    );
    expect(keeper.formatEditUpdate(old, now), same(now));
  });

  group('in the composer', () {
    Future<(TextEditingController, Future<void> Function())> composer(
      WidgetTester tester,
    ) async {
      showDetails.value = false;
      final fake = FakeDaemon([chat('c', 'claude', 'Bakery')]);
      final d = await openApp(tester, fake, size: const Size(1200, 700));
      final field = find.descendant(
        of: find.byType(Composer),
        matching: find.byType(TextField),
      );
      await tester.tap(field);
      await tester.pump();
      return (
        tester.widget<TextField>(field).controller!,
        () => closeView(tester, d),
      );
    }

    Future<void> paste(WidgetTester tester, String text) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? {'text': text} : null,
      );
      await press(tester, LogicalKeyboardKey.keyV, cmd: true, settle: false);
      await tester.pump();
    }

    testWidgets('a paste into a block lengthens its fences; one undo puts '
        'the box back as it was', (tester) async {
      final (c, close) = await composer(tester);
      c.value = _value('Why?\n```\n|\n```');
      await tester.pump(const Duration(seconds: 1)); // its own undo step
      await paste(tester, _reply);
      await tester.pump(const Duration(seconds: 1));
      expect(_marked(c.value), 'Why?\n````\n$_reply|\n````');
      await press(tester, LogicalKeyboardKey.keyZ, cmd: true, settle: false);
      expect(_marked(c.value), 'Why?\n```\n|\n```');
      await close();
    }, variant: onMac);

    testWidgets('a paste in command mode is left as pasted', (tester) async {
      final (c, close) = await composer(tester);
      c.value = _value('!cat <<EOF\n```\n|\n```');
      await tester.pump();
      await paste(tester, _reply);
      expect(c.text, '!cat <<EOF\n```\n$_reply\n```');
      await close();
    }, variant: onMac);

    testWidgets('typing the fence that ends the block lengthens both', (
      tester,
    ) async {
      final (c, close) = await composer(tester);
      c.value = _value('```\n$_reply\n``|');
      await tester.pump();
      await tester.enterText(
        find.descendant(
          of: find.byType(Composer),
          matching: find.byType(TextField),
        ),
        '```\n$_reply\n```',
      );
      await tester.pump();
      expect(c.text, '````\n$_reply\n````');
      await close();
    }, variant: onMac);
  });
}
