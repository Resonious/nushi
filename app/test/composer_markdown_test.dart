import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/review_cards.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/spelling/spell_check.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'spell_harness.dart';

// The composer's Markdown (ADR 0160): bold, italic, strike, links and line
// prefixes drawn as Markdown reads them, an inline construct's markers
// hidden while the caret is elsewhere, and the field still plain text's:
// what's sent, the caret, the selection and the lines' height.

const _sample =
    '## Plan for the next build\n'
    'Make the **parser** faster, keep _old_ names, ~~drop~~ the cache.\n'
    '> The first draft was ***far*** too slow.\n'
    '- read the [guide](https://example.com/guide) first\n'
    '2. run `make check`, then *ship* it, and **日本語 🎉** too\n'
    '```go\nfunc main() { println("**not bold**") }\n```';

/// The style of the character at [offset] as drawn.
TextStyle? _styleAt(WidgetTester tester, int offset) {
  var at = 0;
  TextStyle? found;
  editable(tester).text!.visitChildren((span) {
    final text = (span as TextSpan).text;
    if (text == null) return true;
    if (offset < at + text.length) {
      found = span.style;
      return false;
    }
    at += text.length;
    return true;
  });
  return found;
}

/// Whether the character at [offset] takes room when drawn.
bool _shown(WidgetTester tester, int offset) =>
    _styleAt(tester, offset)?.fontSize != 0;

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

Future<void> _select(WidgetTester tester, TextSelection s) async {
  final text = tester.state<EditableTextState>(find.byType(EditableText));
  text.userUpdateTextEditingValue(
    text.textEditingValue.copyWith(selection: s),
    SelectionChangedCause.keyboard,
  );
  await tester.pump();
}

/// Draws the box again, its Markdown on or off.
Future<void> _styled(WidgetTester tester, ComposerText text, bool on) async {
  text.drawsMarkdown = on;
  tester.element(find.byType(EditableText)).markNeedsBuild();
  await tester.pump();
}

/// Each offset's caret: its top and height, the line it's on.
List<(double, double)> _lines(WidgetTester tester, String text) {
  final e = editable(tester);
  return [
    for (var i = 0; i <= text.length; i++)
      if (e.getLocalRectForCaret(TextPosition(offset: i)) case final r)
        (r.top, r.height),
  ];
}

/// A Japanese font and the emoji font from the Mac, loaded once and set
/// as the box's text's fallback, so a render draws `日本語 🎉` rather than
/// empty boxes (a test has no system fallback). Nothing where the Mac's
/// fonts aren't there.
Future<void> _renderFonts(WidgetTester tester) async {
  const fonts = {
    'Render CJK': '/System/Library/Fonts/Hiragino Sans GB.ttc',
    'Apple Color Emoji': '/System/Library/Fonts/Apple Color Emoji.ttc',
  };
  if (!_fontsLoaded) {
    for (final MapEntry(key: family, value: path) in fonts.entries) {
      final file = File(path);
      if (!file.existsSync()) return;
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
      await tester.runAsync(loader.load);
    }
    _fontsLoaded = true;
  }
  NushiTheme.debugUiFallback = fonts.keys.toList();
}

bool _fontsLoaded = false;

void main() {
  setUpAll(loadFonts);

  spellTest('what is sent is the text as typed, every marker in it', (
    tester,
  ) async {
    final (_, chat) = await spellBox(tester, FakeSpeller({}), width: 900);
    await typed(tester, _sample);
    expect(editable(tester).text!.toPlainText(), _sample);
    expect(_shown(tester, 36), isFalse, reason: 'a hidden bold marker');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(sentPrompts().single.text, _sample);
    expect(chat.draft.text.text, isEmpty);
  });

  spellTest('styling moves no line, changes no height, and leaves the caret '
      'and the selection where they were', (tester) async {
    final (_, chat) = await spellBox(
      tester,
      FakeSpeller({}),
      width: 1700,
      height: 600,
    );
    await typed(tester, _sample);
    final text = chat.draft.text;
    const sel = TextSelection(baseOffset: 30, extentOffset: 80);
    await _select(tester, sel);
    final styled = _lines(tester, _sample);
    final height = tester.getSize(find.byType(TextField)).height;
    await _styled(tester, text, false);
    expect(_lines(tester, _sample), styled);
    expect(tester.getSize(find.byType(TextField)).height, height);
    expect(text.selection, sel);
    await _styled(tester, text, true);
    expect(text.selection, sel);
    expect(text.text, _sample);
  });

  group('markers', () {
    // "a **bc** d": bold from 2 to 8, its markers 2 to 4 and 6 to 8.
    const text = 'a **bc** d';

    spellTest('hide with the caret away, show muted with it in or next to '
        'the construct', (tester) async {
      await spellBox(tester, FakeSpeller({}), text: text);
      for (final (caret, shown) in [
        (0, false),
        (1, false),
        (2, true), // right before the opening marker
        (3, true),
        (5, true),
        (7, true),
        (8, true), // right after the closing one
        (9, false),
        (10, false),
      ]) {
        await _select(tester, TextSelection.collapsed(offset: caret));
        for (final at in [2, 3, 6, 7]) {
          expect(_shown(tester, at), shown, reason: 'caret at $caret, $at');
        }
        if (shown) {
          expect(_styleAt(tester, 2)!.color, Tokens.dark.textMuted);
        }
        expect(_styleAt(tester, 4)!.fontWeight, FontWeight.w600);
        expect(editable(tester).text!.toPlainText(), text);
      }
    });

    spellTest('each nested construct shows its own', (tester) async {
      // "*a **b** c*": italic 0 to 11, bold 3 to 8.
      await spellBox(tester, FakeSpeller({}), text: '*a **b** c*');
      await _select(tester, const TextSelection.collapsed(offset: 2));
      expect(_shown(tester, 0), isTrue);
      expect(_shown(tester, 3), isFalse, reason: 'outside the bold');
      await _select(tester, const TextSelection.collapsed(offset: 6));
      expect(_shown(tester, 0), isTrue);
      expect(_shown(tester, 3), isTrue);
      final b = _styleAt(tester, 5)!;
      expect((b.fontWeight, b.fontStyle), (FontWeight.w600, FontStyle.italic));
    });

    spellTest('a link hides its brackets and URL, its text in the link '
        'color', (tester) async {
      const link = 'see [docs](https://example.com) now';
      await spellBox(tester, FakeSpeller({}), text: link);
      await _select(tester, const TextSelection.collapsed(offset: 0));
      expect(_shown(tester, 4), isFalse);
      expect(_shown(tester, 9), isFalse);
      expect(_shown(tester, 20), isFalse);
      expect(_styleAt(tester, 5)!.color, Tokens.dark.link);
      await _select(tester, const TextSelection.collapsed(offset: 6));
      expect(_shown(tester, 20), isTrue);
      expect(_styleAt(tester, 20)!.color, Tokens.dark.textMuted);
    });

    spellTest('a line prefix is never hidden, only muted', (tester) async {
      await spellBox(
        tester,
        FakeSpeller({}),
        text: '# Title\n> quoted\n- item',
      );
      await _select(tester, const TextSelection.collapsed(offset: 0));
      for (final at in [0, 8, 17]) {
        expect(_shown(tester, at), isTrue);
        expect(_styleAt(tester, at)!.color, Tokens.dark.textMuted);
      }
      expect(_styleAt(tester, 3)!.fontWeight, FontWeight.w600);
      expect(_styleAt(tester, 3)!.fontSize, isNot(0));
    });

    spellTest('backspace right after a construct deletes a marker that '
        'shows, never a hidden one', (tester) async {
      final (_, chat) = await spellBox(tester, FakeSpeller({}));
      await typed(tester, 'a **bc** d');
      await _select(tester, const TextSelection.collapsed(offset: 8));
      expect(_shown(tester, 7), isTrue);
      await _key(tester, LogicalKeyboardKey.backspace);
      expect(chat.draft.text.text, 'a **bc* d');
      await _select(tester, const TextSelection.collapsed(offset: 9));
      await typed(tester, 'a [docs](https://example.com) b');
      await _select(tester, const TextSelection.collapsed(offset: 29));
      expect(_shown(tester, 28), isTrue, reason: "the link's )");
      expect(_shown(tester, 8), isTrue, reason: 'its URL');
    });

    spellTest('a marker being composed shows, wherever the caret is', (
      tester,
    ) async {
      final (_, chat) = await spellBox(tester, FakeSpeller({}));
      chat.draft.text.value = const TextEditingValue(
        text: 'a `cd`x',
        selection: TextSelection.collapsed(offset: 7),
        composing: TextRange(start: 5, end: 7),
      );
      await tester.pump();
      expect(_shown(tester, 5), isTrue);
      expect(_shown(tester, 2), isTrue);
    });

    spellTest('the caret steps over a hidden marker one character at a '
        'time', (tester) async {
      final (_, chat) = await spellBox(tester, FakeSpeller({}), width: 900);
      await typed(tester, 'a **bc');
      expect(chat.draft.text.markdown, isEmpty, reason: 'not closed yet');
      expect(_shown(tester, 2), isTrue);
      await typed(tester, text);
      expect(_shown(tester, 7), isFalse);
      for (final want in [9, 8, 7, 6]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(chat.draft.text.selection.baseOffset, want);
      }
      expect(_shown(tester, 7), isTrue);
      expect(chat.draft.text.text, text);
    });
  });

  group('a pointer', () {
    // "xx **bold** yy": bold from 3 to 11, its text from 5 to 9.
    const text = 'xx **bold** yy';

    /// Where character [offset] is drawn, [dx] in from its left edge.
    Offset char(WidgetTester tester, int offset, double dx) {
      final e = editable(tester);
      final box = e
          .getBoxesForSelection(
            TextSelection(baseOffset: offset, extentOffset: offset + 1),
          )
          .single;
      return e.localToGlobal(Offset(box.left + dx, box.toRect().center.dy));
    }

    Future<TestGesture> click(WidgetTester tester, Offset at) async {
      final g = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
      await g.up();
      await tester.pump(const Duration(milliseconds: 50));
      return g;
    }

    for (final (name, dx) in [('its left edge', 1.0), ('its middle', 3.0)]) {
      spellTest('double clicking a bold word at $name selects the word, '
          'its markers showing only once the clicks are done', (tester) async {
        final (_, chat) = await spellBox(tester, FakeSpeller({}), text: text);
        await _select(tester, const TextSelection.collapsed(offset: 14));
        final at = char(tester, dx == 1 ? 5 : 6, dx);
        final g = await click(tester, at);
        expect(_shown(tester, 3), isFalse, reason: 'between the clicks');
        await g.down(at);
        await g.up();
        await tester.pump();
        expect(
          chat.draft.text.selection,
          const TextSelection(baseOffset: 5, extentOffset: 9),
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(_shown(tester, 3), isTrue);
        expect(chat.draft.text.text, text);
      });
    }

    spellTest('dragging across a bold word selects what was under the '
        'pointer', (tester) async {
      final (_, chat) = await spellBox(tester, FakeSpeller({}), text: text);
      await _select(tester, const TextSelection.collapsed(offset: 14));
      final g = await tester.startGesture(
        char(tester, 5, 1),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (final c in [6, 7, 8]) {
        await g.moveTo(char(tester, c, 3));
        await tester.pump();
      }
      final d = editable(tester)
          .getBoxesForSelection(
            const TextSelection(baseOffset: 8, extentOffset: 9),
          )
          .single;
      await g.moveTo(
        editable(tester)
            .localToGlobal(Offset(d.right - 1, d.toRect().center.dy)),
      );
      await tester.pump();
      await g.up();
      await tester.pump();
      expect(
        chat.draft.text.selection,
        const TextSelection(baseOffset: 5, extentOffset: 9),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(_shown(tester, 3), isTrue);
    });
  });

  spellTest('text being composed in bold is underlined and still bold', (
    tester,
  ) async {
    final (_, chat) = await spellBox(tester, FakeSpeller({}));
    chat.draft.text.value = const TextEditingValue(
      text: 'a **かな** b',
      selection: TextSelection.collapsed(offset: 6),
      composing: TextRange(start: 4, end: 6),
    );
    await tester.pump();
    final style = _styleAt(tester, 4)!;
    expect(style.fontWeight, FontWeight.w600);
    expect(style.decoration, TextDecoration.underline);
    expect(editable(tester).text!.toPlainText(), 'a **かな** b');
  });

  spellTest('a misspelt word in bold is still marked', (tester) async {
    final (_, chat) = await spellBox(tester, FakeSpeller({'chekc'}));
    await typed(tester, 'a **chekc** and *chekc* ');
    expect(flagged(chat), ['chekc', 'chekc']);
    expect(underlined(tester).map((u) => u.$1), ['chekc', 'chekc']);
    expect(_styleAt(tester, 4)!.fontWeight, FontWeight.w600);
  });

  spellTest('a misspelt or composed word in strike keeps its line through', (
    tester,
  ) async {
    final (_, chat) = await spellBox(tester, FakeSpeller({}));
    await typed(tester, 'a ~~chekc~~ b ');
    // Typed, a word after a tilde isn't checked (it reads as a path), so
    // the flag is put on by hand: what's drawn is what's tested.
    final text = chat.draft.text
      ..mark(const [(start: 4, end: 9, word: 'chekc')], 'a ~~chekc~~ b ');
    tester.element(find.byType(EditableText)).markNeedsBuild();
    await tester.pump();
    expect(text.marks, hasLength(1));
    final flaggedStyle = _styleAt(tester, 5)!;
    expect(
      flaggedStyle.decoration!.contains(TextDecoration.lineThrough),
      isTrue,
    );
    expect(flaggedStyle.decoration!.contains(TextDecoration.underline), isTrue);
    expect(flaggedStyle.decorationStyle, TextDecorationStyle.dotted);
    chat.draft.text.value = const TextEditingValue(
      text: 'a ~~かな~~ b',
      selection: TextSelection.collapsed(offset: 6),
      composing: TextRange(start: 4, end: 6),
    );
    await tester.pump();
    final composed = _styleAt(tester, 4)!;
    expect(composed.decoration!.contains(TextDecoration.lineThrough), isTrue);
    expect(composed.decoration!.contains(TextDecoration.underline), isTrue);
  });

  testWidgets('a review comment box draws its Markdown too', (tester) async {
    final text = ComposerText()..text = 'Use **one** pass, not _two_.';
    addTearDown(text.dispose);
    await tester.pumpWidget(
      themed(
        ReviewCommentBox(
          lines: 'Line 3',
          controller: text,
          onSave: (_) {},
          onCancel: () {},
        ),
      ),
    );
    await tester.pump();
    expect(_styleAt(tester, 6)!.fontWeight, FontWeight.w600);
    expect(_styleAt(tester, 23)!.fontStyle, FontStyle.italic);
  });

  for (final b in Brightness.values) {
    final tokens = b == Brightness.dark ? Tokens.dark : Tokens.light;
    for (final width in [1700.0, 720.0]) {
      renderTest('composer with Markdown, ${b.name}, ${width.toInt()}', (
        tester,
      ) async {
        await _renderFonts(tester);
        final (d, chat) = await spellBox(
          tester,
          FakeSpeller({}),
          tokens: tokens,
          width: width,
          height: 420,
        );
        await typed(tester, _sample);
        final name = 'composer-md-${b.name}-${width.toInt()}';
        Future<void> at(int caret, String suffix) async {
          await _select(tester, TextSelection.collapsed(offset: caret));
          await render(tester, find.byKey(const Key('window')), '$name$suffix');
        }

        await at(40, ''); // in "parser"
        await at(_sample.length, '-end'); // scrolled to the closing fence
        if (width > 1000) {
          await at(_sample.indexOf('**parser**') + 10, '-after-bold');
          await at(_sample.indexOf('guide](') + 2, '-in-link');
          await at(_sample.indexOf('make check') + 4, '-in-code');
          await at(_sample.indexOf('~~drop') + 4, '-in-strike');
        }
        await _select(tester, const TextSelection.collapsed(offset: 40));
        await _styled(tester, chat.draft.text, false);
        await render(tester, find.byKey(const Key('window')), '$name-plain');
        await closeView(tester, d);
      }, variant: onMac);
    }
  }

  renderTest('review comment box with Markdown', (tester) async {
    viewport(tester, const Size(720, 260));
    final text = ComposerText()
      ..text =
          'Use **one** pass here, not _two_: see '
          '[the notes](https://example.com/notes).\n'
          '- keep `parse()` as it is\n> it was ~~fast~~ enough';
    addTearDown(text.dispose);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('window'),
        child: themed(
          ReviewCommentBox(
            lines: 'Lines 3 to 5',
            controller: text,
            onSave: (_) {},
            onCancel: () {},
          ),
          banner: false,
        ),
      ),
    );
    await tester.pump();
    await render(
      tester,
      find.byKey(const Key('window')),
      'composer-md-review-comment',
    );
  }, variant: onMac);
}
