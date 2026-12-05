import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/blame_gutter.dart' show BlameShown;
import 'package:nushi/editor/sumi_theme.dart' show codeTextTheme;
import 'package:nushi/editor/sumi_view.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/preview/preview_find.dart' show FindSlot, FindSlotScope;
import 'package:nushi/settings/settings.dart' show showWhitespace;
import 'package:nushi/theme/theme.dart';
import 'package:nushi/theme/tokyo_night.dart';
import 'package:sumi/sumi.dart';

import 'blame_cells_test.dart' show blamed;
import 'change_marks_test.dart' show changeBase, changeShown;
import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';
import 'ime_helpers.dart';
import 'shown_source.dart';

// The code view's goldens (spec C.4.3, TL9): 1 a mixed line with the
// caret after a wide character; 2 a selection across scripts; 4 Japanese
// wrapped at 720; 5 other scripts and a 6-digit gutter; 6 a fold and its
// chip; 7 highlighting in 5 languages; 8 whitespace, special marks and
// guides; 9 Blame and change marks; each light and dark. B-PAINT-5:
// code on a find's fills and the selection in Tokyo Night. B-HL-9:
// today's colours in every built-in theme, Go's parameters among them.
// Japanese draws in sumi's CJK test subset, loaded by path.

const ValueKey<String> _key = ValueKey('sumi');

/// [view] in [tokens] at [size], its queued work run and its spans
/// settled.
Future<void> _show(
  WidgetTester tester,
  Widget view, {
  required Tokens tokens,
  Size size = const Size(520, 160),
}) async {
  viewport(tester, Size(size.width + 40, size.height + 40));
  await tester.pumpWidget(
    themed(
      tokens: tokens,
      banner: false,
      Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: _key,
          child: ColoredBox(
            color: tokens.base,
            child: SizedBox.fromSize(size: size, child: view),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
}

/// Runs the queued work of every code view shown until each one's spans
/// have settled; fails after 50 frames.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 50; i++) {
    await flushWork(tester);
    final views = tester.widgetList<CodeText>(find.byType(CodeText));
    if (views.every((v) => v.controller.debugSpansSettled)) return;
  }
  fail('the spans never settled');
}

/// Gives the code view the focus, so its caret and selection show.
Future<void> _focus(WidgetTester tester) async {
  tester
      .widget<Focus>(
        find
            .descendant(of: find.byType(CodeText), matching: find.byType(Focus))
            .first,
      )
      .focusNode!
      .requestFocus();
  await tester.pump();
}

Future<void> _matches(WidgetTester tester, String name) =>
    expectLater(find.byKey(_key), matchesGoldenFile('goldens/sumi_$name.png'));

/// Invented lines in other scripts, numbered past 100,000.
String _scripts() => [
  for (var i = 0; i < 100020; i++)
    switch (i % 5) {
      0 => 'title := "λόγος and ψυχή" // Greek',
      1 => 'greeting = "привет, мир" # Cyrillic',
      2 => 'word = "café, naïve, façade" -- accents',
      3 => 'wide = "１ＡＢ and ｱｶﾞ" // full and half width',
      _ => 'note = "日本語 mixed with English"',
    },
].join('\n');

/// Invented code in five languages.
const _languages = {
  'reader.go':
      'func reader(count int) int {\n'
      '\treturn count * 2 // twice\n'
      '}\n',
  'brew.py':
      'def brew(tea: str) -> str:\n'
      '    """Pours it."""\n'
      '    return f"{tea} ready"\n',
  'pour.ts':
      'export function pour(cups: number): string {\n'
      '  return `\${cups} cups`;\n'
      '}\n',
  'steep.rs':
      'fn steep(minutes: u32) -> u32 {\n'
      '    minutes + 1 // longer\n'
      '}\n',
  'kettle.yaml':
      'kettle:\n'
      '  size: 2 # litres\n'
      '  name: "still"\n',
};

void main() {
  setUpAll(loadFonts);
  setUp(cjkFallback);

  for (final (name, tokens) in [
    ('light', Tokens.light),
    ('dark', Tokens.dark),
  ]) {
    testWidgets('1: a mixed line, the caret after a wide character, $name', (
      tester,
    ) async {
      const text =
          'func 名前(値 int) {\n'
          '\t// 日本語 and English, mixed\n'
          '}\n';
      await _show(
        tester,
        const CodeTextView(text, path: 'name.go'),
        tokens: tokens,
        size: const Size(420, 90),
      );
      await _focus(tester);
      shownController(tester).selection = CodeSelection.caret(
        text.indexOf('前') + 1,
      );
      await tester.pump();
      await _matches(tester, 'caret_$name');
    }, variant: onMac);

    testWidgets('2: a selection across scripts, $name', (tester) async {
      const text =
          'let 文字 = "日本語 and text"\n'
          'next 東京 line, then more\n';
      await _show(
        tester,
        const CodeTextView(text, path: 'mixed.txt'),
        tokens: tokens,
        size: const Size(420, 70),
      );
      await _focus(tester);
      shownController(tester).selection = CodeSelection.single(
        SelectionRange(text.indexOf('本'), text.indexOf('line')),
      );
      await tester.pump();
      await _matches(tester, 'selection_$name');
    }, variant: onMac);

    testWidgets('4: Japanese wrapped at 720, $name', (tester) async {
      final text =
          '# 読み込み\n\n'
          '${List.filled(6, '日本語の文と English words が一つの行に入る。').join()}\n'
          '次の行: 東京 and 山川, 小さい。\n';
      await _show(
        tester,
        CodeTextView(text, path: 'notes.txt'),
        tokens: tokens,
        size: const Size(720, 200),
      );
      await _matches(tester, 'japanese_720_$name');
    }, variant: onMac);

    testWidgets('5: other scripts and a 6-digit gutter, $name', (tester) async {
      await _show(
        tester,
        CodeTextView(_scripts(), path: 'scripts.txt', wrap: false),
        tokens: tokens,
        size: const Size(520, 110),
      );
      shownController(tester).restore(const CodePlace(topLine: 100010));
      await tester.pump();
      await _matches(tester, 'scripts_gutter_$name');
    }, variant: onMac);

    testWidgets('7: highlighting in five languages, $name', (tester) async {
      await _show(
        tester,
        Column(
          children: [
            for (final MapEntry(key: path, value: text) in _languages.entries)
              SizedBox(height: 64, child: CodeTextView(text, path: path)),
          ],
        ),
        tokens: tokens,
        size: const Size(460, 320),
      );
      await _matches(tester, 'syntax_5_$name');
    }, variant: onMac);

    testWidgets('8: whitespace, special marks and guides, $name', (
      tester,
    ) async {
      showWhitespace.value = true;
      const text =
          'func pour() {\n'
          '\tcups := 2  \n'
          '\tif cups > 1 {\n'
          '\t\tname := "a\u3000b\u00A0c"\n'
          '\t\tmark := "x\u202Ey\u200Bz"\n'
          '\t}\n'
          '}\n';
      await _show(
        tester,
        const CodeTextView(text, path: 'pour.go', guides: true),
        tokens: tokens,
        size: const Size(420, 140),
      );
      await _matches(tester, 'whitespace_guides_$name');
    }, variant: onMac);

    testWidgets('9: Blame and change marks, $name', (tester) async {
      await _show(
        tester,
        CodeTextView(
          changeShown,
          path: 'main.go',
          base: changeBase,
          blame: BlameShown(blamed, onOpen: (_) {}),
        ),
        tokens: tokens,
        size: const Size(620, 280),
      );
      await _matches(tester, 'blame_marks_$name');
    }, variant: onMac);
  }

  // 3: the composing underline (spec C.4.3, FX21): an editable view with
  // marked Japanese text, its underline in the theme's composing ink.
  group('3', () {
    for (final (name, tokens) in [
      ('light', Tokens.light),
      ('dark', Tokens.dark),
    ]) {
      testWidgets('3: the composing underline, $name', (tester) async {
        final c = CodeTextController(
          'let name = "";\nnext line\n',
          readOnly: false,
        );
        addTearDown(c.dispose);
        await _show(
          tester,
          Builder(
            builder: (context) =>
                CodeText(controller: c, theme: codeTextTheme(context)),
          ),
          tokens: tokens,
          size: const Size(420, 70),
        );
        await _focus(tester);
        c.selection = CodeSelection.caret('let name = "'.length);
        await tester.pump();
        await compose(tester, 'にほんご');
        await _matches(tester, 'composing_$name');
      }, variant: onMac);
    }
  });

  // 6: a fold and its chip (spec C.4.3, B.8.2): `reader` folded behind
  // its `›` and its `…` chip, its closer on the row below; the pointer
  // over the gutter, so `writer`'s open `⌄` shows beside it.
  group('6', () {
    for (final (name, tokens) in [
      ('light', Tokens.light),
      ('dark', Tokens.dark),
    ]) {
      testWidgets('6: a fold and its chip, $name', (tester) async {
        const text =
            'package beds\n'
            '\n'
            'func reader() int {\n'
            '\tcount := 1\n'
            '\treturn count\n'
            '}\n'
            '\n'
            'func writer() {\n'
            '\twrite()\n'
            '}\n';
        await _show(
          tester,
          const CodeTextView(text, path: 'beds.go'),
          tokens: tokens,
          size: const Size(420, 150),
        );
        expect(shownController(tester).fold(2), isTrue);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(
          location:
              tester.getTopLeft(find.byType(CodeText)) + const Offset(8, 8),
        );
        addTearDown(mouse.removePointer);
        await tester.pump();
        await _matches(tester, 'fold_$name');
      }, variant: onMac);
    }
  });

  for (final (name, tokens) in [
    ('light', tokyoNightLight),
    ('dark', tokyoNightDark),
  ]) {
    // B-PAINT-5: code on a hit, the current match and the selection.
    testWidgets('ink on fills, Tokyo Night $name', (tester) async {
      const text =
          'package tally\n'
          '\n'
          '// total is what Sum gives back.\n'
          'func Sum(xs []int) int {\n'
          '\ttotal := 0 // the total so far\n'
          '\treturn total\n'
          '}\n';
      final slot = FindSlot();
      await _show(
        tester,
        FindSlotScope(
          slot: slot,
          child: const CodeTextView(text, path: 'tally.go'),
        ),
        tokens: tokens,
        size: const Size(460, 150),
      );
      await _focus(tester);
      slot.view!
        ..open()
        ..query = 'total';
      await tester.pumpAndSettle();
      // The last line selected too: a hit under the selection.
      final c = shownController(tester);
      final start = text.indexOf('\treturn');
      c.selection = CodeSelection.single(
        SelectionRange(start, text.indexOf('}', start)),
      );
      await tester.pumpAndSettle();
      await _matches(tester, 'ink_tokyo_night_$name');
    }, variant: onMac);
  }

  // B-HL-9: Go's parameter keeps its own ink (v0.61.0).
  testWidgets("syntax: every built-in theme's colours", (tester) async {
    const text =
        'func area(width int, height int) int {\n'
        '\treturn width * height // in cells\n'
        '}\n';
    await _show(
      tester,
      Column(
        children: [
          for (final theme in builtInThemes)
            for (final tokens in [theme.dark, theme.light])
              Theme(
                data: NushiTheme(tokens).toThemeData(),
                child: ColoredBox(
                  color: tokens.base,
                  child: const SizedBox(
                    height: 56,
                    child: CodeTextView(text, path: 'area.go'),
                  ),
                ),
              ),
        ],
      ),
      tokens: Tokens.dark,
      size: Size(460, 56.0 * 2 * builtInThemes.length),
    );
    await _matches(tester, 'syntax_themes');
  }, variant: onMac);
}
