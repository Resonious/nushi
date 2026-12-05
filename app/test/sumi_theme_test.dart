import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/transcript_find.dart' show findColors;
import 'package:nushi/editor/sumi_theme.dart';
import 'package:nushi/editor/syntax.dart' show codeOnTintContrast;
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/contrast.dart';
import 'package:nushi/theme/theme.dart';
import 'package:sumi/sumi.dart';

import 'harness.dart';

/// The theme [tokens] give, built in a plain app of them.
Future<CodeTextTheme> _themeIn(WidgetTester tester, Tokens tokens) async {
  late CodeTextTheme built;
  await tester.pumpWidget(
    themed(
      tokens: tokens,
      Builder(
        builder: (context) {
          built = codeTextTheme(context);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return built;
}

void main() {
  for (final (name, tokens) in [
    ('dark', Tokens.dark),
    ('light', Tokens.light),
  ]) {
    group(name, () {
      testWidgets('built again from the same tokens it is equal, so a view '
          'keeps its laid-out lines', (tester) async {
        final a = await _themeIn(tester, tokens);
        final b = await _themeIn(tester, tokens);
        expect(identical(a, b), isFalse);
        expect(identical(a.spanStyles, b.spanStyles), isFalse);
        expect(a, b);
        expect(a.hashCode, b.hashCode);
      });

      testWidgets('code in the code font at 12 on a whole-pixel line, '
          'ligatures off, no letter spacing', (tester) async {
        final t = await _themeIn(tester, tokens);
        final theme = NushiTheme(tokens);
        expect(t.text.fontFamily, theme.codeFamily);
        expect(t.text.fontFamilyFallback, theme.codeFallback);
        expect(t.text.fontSize, 12);
        expect(t.text.fontSize! * t.text.height!, (12 * 1.45).round());
        expect(t.text.letterSpacing, isNull);
        expect(t.text.fontFeatures, [
          const FontFeature.disable('liga'),
          const FontFeature.disable('calt'),
        ]);
        expect(t.text.color, tokens.text);
        expect(t.lineNumber.fontSize, 12);
        expect(t.lineNumber.color, tokens.textMuted);
        expect(t.background, tokens.base);
      });

      testWidgets('every capture has its ink, by its index', (tester) async {
        final t = await _themeIn(tester, tokens);
        expect(t.spanStyles, hasLength(Capture.values.length));
        for (final c in Capture.values) {
          final ink = tokens.ink(c);
          expect(
            t.spanStyles[c.index],
            SpanStyle(ink.color, italic: ink.italic, bold: ink.bold),
            reason: c.name,
          );
        }
      });

      testWidgets("the caret, the selection and the find's fills are the "
          "app's", (tester) async {
        final t = await _themeIn(tester, tokens);
        final find = findColors(tokens);
        expect(t.caret, tokens.text);
        expect(t.caretWidth, 1.5);
        expect(t.caretLineNumber, tokens.textSecondary);
        expect(t.selection, tokens.textSelection);
        expect(t.selectionUnfocused, tokens.textSelection);
        expect(t.currentLine, isNull);
        expect(
          (t.hit, t.current, t.currentEdge),
          (find.hit, find.now, find.edge),
        );
        expect((t.markRadius, t.markInflate), (3, 1));
        expect((t.special, t.specialFill), (tokens.needs, tokens.needsSoft));
        expect(t.inkOnFill, CodeOnFills(tokens.base));
      });

      testWidgets('code on a fill keeps 3:1 where it read so on the pane, '
          'and an ink that reads stays as published', (tester) async {
        final t = await _themeIn(tester, tokens);
        final fills = t.inkOnFill;
        final hit = Color.alphaBlend(t.hit, tokens.base);
        final current = Color.alphaBlend(t.current, tokens.base);
        for (final fill in [hit, current]) {
          for (final style in t.spanStyles) {
            final own = contrast(style.color, tokens.base);
            final shown = fills.inkOn(style.color, fill);
            expect(
              contrast(shown, fill),
              greaterThanOrEqualTo(
                (own < codeOnTintContrast ? own : codeOnTintContrast) - 0.01,
              ),
            );
            if (contrast(style.color, fill) >= codeOnTintContrast) {
              expect(shown, style.color);
            }
          }
        }
      });
    });
  }

  testWidgets('a selection colour above the view is the one it paints', (
    tester,
  ) async {
    late CodeTextTheme built;
    const picked = Colors.orange;
    await tester.pumpWidget(
      themed(
        DefaultSelectionStyle(
          selectionColor: picked,
          child: Builder(
            builder: (context) {
              built = codeTextTheme(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    expect(built.selection, picked);
  });

  test('two CodeOnFills compare by their background', () {
    expect(
      CodeOnFills(Tokens.dark.base),
      CodeOnFills(Color(Tokens.dark.base.toARGB32())),
    );
    expect(
      CodeOnFills(Tokens.dark.base),
      isNot(CodeOnFills(Tokens.light.base)),
    );
  });
}
