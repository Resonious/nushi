import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart' show NushiApp;
import 'package:nushi/transcript/vim/transcript_vim.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_app.dart';

// Round 2 of the transcript's Vim keys through real key events: counts,
// W B E ^ ge gE, f t F T with ; and ,, the text objects and yy.

/// An answer with punctuation, quotes, nested brackets and an indented
/// code line.
final List<Item> _items = [
  userSays('u', 'What runs first?'),
  agentSays(
    'a',
    'Run foo.bar(x, "a b") now, then stop.\n\n'
        'Next (one (two) three) end.\n\n'
        '```\n'
        '    indented = [1, 2]\n'
        '```',
  ),
];

/// The app on [items] with the mode entered: a click in the transcript,
/// then Esc. The cursor starts on the answer's first character.
Future<(Daemon, TranscriptVim)> _normal(
  WidgetTester tester, {
  List<Item>? items,
}) async {
  final (d, _) = await vimApp(tester, items: items ?? _items);
  final at = items == null ? 'What runs' : 'A second paragraph';
  await tester.tap(find.textContaining(at), kind: PointerDeviceKind.mouse);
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
  setUpAll(loadFonts);

  testWidgets('a count repeats a motion, stopping where the motion stops; '
      r'G and gg ignore it; 2$ ends the next line', (tester) async {
    final (d, vim) = await _normal(tester, items: vimItems);
    expect(_at(tester, vim), startsWith('The cache'));
    await vimType(tester, '3w');
    expect(_at(tester, vim), startsWith('warm.'));
    await vimType(tester, '2b');
    expect(_at(tester, vim), startsWith('cache'));
    await vimType(tester, '0');
    expect(_at(tester, vim), startsWith('The cache'));
    await vimType(tester, '10l');
    expect(_at(tester, vim), startsWith('is warm'));
    await vimType(tester, '99l');
    expect(_at(tester, vim), startsWith('.\nA second'));
    expect(vim.hint, isNull, reason: 'it moved, if not all the way');
    await vimType(tester, '02j');
    expect(_at(tester, vim), startsWith('•\nfirst item'));
    await vimType(tester, '2k');
    expect(_at(tester, vim), startsWith('The cache'));
    await vimType(tester, r'2$');
    expect(_at(tester, vim), startsWith('.\n•\nfirst'));
    await vimType(tester, '5G');
    expect(_at(tester, vim), '9');
    await vimType(tester, '3gg');
    expect(_at(tester, vim), 'How warm is the cache?');
    expect(vim.pending, '');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('W B E take punctuation into words; ge and gE end the word '
      'before; ^ skips a code line’s indent', (tester) async {
    final (d, vim) = await _normal(tester);
    expect(_at(tester, vim), startsWith('Run foo'));
    await vimType(tester, 'WW');
    expect(_at(tester, vim), startsWith('"a b")'));
    await vimType(tester, 'B');
    expect(_at(tester, vim), startsWith('foo.bar'));
    await vimType(tester, 'E');
    expect(_at(tester, vim), startsWith(', "a'));
    await vimType(tester, 'gE');
    expect(_at(tester, vim), startsWith('n foo'));
    await vimType(tester, 'wge');
    expect(_at(tester, vim), startsWith('n foo'));
    await vimType(tester, 'G^');
    expect(_at(tester, vim), startsWith('indented'));
    await vimType(tester, '0');
    expect(_at(tester, vim), startsWith('    indented'));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('f t F T find on the line, a count the count-th; ; and , '
      'repeat it; a find with none there stays and flashes', (tester) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'f(');
    expect(_at(tester, vim), startsWith('(x,'));
    await vimType(tester, 't,');
    expect(_at(tester, vim), startsWith('x,'));
    await vimType(tester, '0');
    await vimType(tester, '4f ');
    expect(_at(tester, vim), startsWith(' now,'));
    await vimType(tester, ';');
    expect(_at(tester, vim), startsWith(' then'));
    await vimType(tester, ',');
    expect(_at(tester, vim), startsWith(' now,'));
    await vimType(tester, 'F.');
    expect(_at(tester, vim), startsWith('.bar'));
    await vimType(tester, 'T(');
    expect(_at(tester, vim), startsWith('.bar'), reason: 'none before');
    expect(vim.hint, VimHint.nothing);
    await vimType(tester, r'$F(');
    expect(_at(tester, vim), startsWith('(x,'), reason: 'back along the line');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a held ; or , goes on repeating, as in Vim', (tester) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'f ');
    expect(_at(tester, vim), startsWith(' foo'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.semicolon, character: ';');
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyRepeatEvent(
        LogicalKeyboardKey.semicolon,
        character: ';',
      );
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.semicolon);
    await tester.pump();
    expect(_at(tester, vim), startsWith(' now,'));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets(r'0, ^, $ and a t right before its character stay without '
      'a flash, as Vim; a find with none on the line flashes', (tester) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, r'00^^$$');
    expect(vim.hint, isNull);
    await vimType(tester, '0t,t,');
    expect(_at(tester, vim), startsWith('x,'));
    expect(vim.hint, isNull);
    await vimType(tester, 'tq');
    expect(vim.hint, VimHint.nothing, reason: 'none on the line');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('in Visual, f extends the selection and a count extends it '
      'further', (tester) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'vf(');
    expect(vimSelected(tester), 'Run foo.bar(');
    await vimType(tester, '2e');
    expect(vimSelected(tester), 'Run foo.bar(x,');
    expect(vim.mode, VimMode.visual);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('text objects: quotes, brackets nested and around, iW and aW', (
    tester,
  ) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'f"vi"');
    expect(vimSelected(tester), 'a b');
    await vimType(tester, 'a"');
    expect(vimSelected(tester), ' "a b"', reason: 'no blank after it');
    await vimType(tester, 'i(');
    expect(vimSelected(tester), 'x, "a b"');
    await vimType(tester, 'a)');
    expect(vimSelected(tester), '(x, "a b")');
    await vimEsc(tester);
    await vimType(tester, '0WviW');
    expect(vimSelected(tester), 'foo.bar(x,');
    await vimType(tester, 'aW');
    expect(vimSelected(tester), 'foo.bar(x, ');
    await vimEsc(tester);
    await vimType(tester, 'j0fwvi(');
    expect(vimSelected(tester), 'two');
    await vimType(tester, 'ob');
    expect(vimSelected(tester), '(two');
    await vimEsc(tester);
    await vimType(tester, 'Fevi(');
    expect(vimSelected(tester), 'one (two) three');
    await vimType(tester, 'iq');
    expect(vim.hint, VimHint.nothing);
    expect(vimSelected(tester), 'one (two) three');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a text object with none at the cursor flashes and keeps the '
      'mode', (tester) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'vi[');
    expect(vim.hint, VimHint.nothing);
    expect(vim.mode, VimMode.visual);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('yy and Y copy the cursor’s logical line with Copied, a count '
      'the lines after it too; the mode and cursor stay', (tester) async {
    final copies = clipboardCopies(tester);
    final (d, vim) = await _normal(tester);
    final was = vim.cursor;
    await vimType(tester, 'wyy');
    expect(copies, ['Run foo.bar(x, "a b") now, then stop.']);
    expect(find.text('Copied'), findsOne);
    expect((vim.mode, vimSelected(tester)), (VimMode.normal, ''));
    await vimType(tester, '0');
    expect(vim.cursor, was);
    await vimType(tester, 'jY');
    expect(copies.last, 'Next (one (two) three) end.');
    await vimType(tester, 'k2yy');
    expect(
      copies.last,
      'Run foo.bar(x, "a b") now, then stop.\n\n'
      'Next (one (two) three) end.',
    );
    expect(vimSelected(tester), '');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('the pill shows what is pending in the hints’ place: a count, '
      'a first key, f waiting, i in Visual; in a narrow pane too', (
    tester,
  ) async {
    String? pending() => switch (find.byKey(const ValueKey('vim pending'))) {
      final f when f.evaluate().isNotEmpty => tester.widget<Text>(f).data,
      _ => null,
    };
    final (d, vim) = await _normal(tester);
    expect(pending(), isNull);
    final shown = <String?>[];
    for (final k in ['1', '2', 'g', 'g', '3', 'f', 'x', 'v', 'i']) {
      await vimType(tester, k);
      shown.add(pending());
    }
    expect(shown, ['1', '12', '12g', null, '3', '3f', null, null, 'i']);
    expect(find.text('Reply'), findsNothing);
    await vimEsc(tester);
    expect((pending(), find.text('Reply').evaluate().length), (null, 1));
    await closeView(tester, d);

    final (narrow, _) = await vimApp(
      tester,
      items: _items,
      size: const Size(400, 800),
    );
    await tester.tap(
      find.textContaining('What runs'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await vimEsc(tester);
    await vimType(tester, '4');
    expect(pending(), '4');
    await closeView(tester, narrow);
  }, variant: onMac);

  testWidgets('a click that moves the cursor lets go of a pending count '
      'and first key, as a click in Vim does', (tester) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, '3g');
    expect(vim.pending, '3g');
    // Not a second click of the one that started the mode.
    await tester.pump(kDoubleTapTimeout);
    await tester.tap(
      find.textContaining('Next (one'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect((vim.mode, vim.pending), (VimMode.normal, ''));
    final was = vim.cursor;
    await vimType(tester, 'g');
    expect((vim.cursor, vim.pending), (was, 'g'), reason: 'no gg');
    await closeView(tester, d);
  }, variant: onMac);

  for (final size in const [Size(1700, 1000), Size(720, 900)]) {
    renderTest('render: a pending count and f in the pill at '
        '${size.width.round()}', (tester) async {
      for (final brightness in renderThemes) {
        final (d, _) = await vimApp(
          tester,
          items: _items,
          size: size,
          brightness: brightness,
        );
        await tester.tap(
          find.textContaining('What runs'),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await vimEsc(tester);
        await vimType(tester, '12f');
        final at = '${size.width.round()}_${brightness.name}';
        await render(tester, find.byType(NushiApp), 'vim_pending_$at');
        await closeView(tester, d);
      }
    }, variant: onMac);
  }
}
