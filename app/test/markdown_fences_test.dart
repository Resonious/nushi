import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/markdown_view.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/markdown/markdown.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'fences_samples.dart';
import 'harness.dart';

// A code block written inside a code block draws as one block, in a user's
// message and an agent's (ADR 0155), its Copy giving its text as written;
// a bare block inside a bare block draws as CommonMark reads it.

void main() {
  setUpAll(loadFonts);

  group('drawn', () {
    /// The code of each code block drawn, in order.
    List<String> drawn(WidgetTester tester) => [
      for (final b in tester.widgetList<CodeBlockView>(
        find.byType(CodeBlockView),
      ))
        'code: ${b.code}',
    ];

    for (final typed in [true, false]) {
      final whose = typed ? "the user's" : "an agent's";
      testWidgets('$whose nested blocks draw as one block, inner fences as '
          'written', (tester) async {
        for (final (text, code) in [
          (nestedWithLanguage, _inside(nestedWithLanguage)),
          (nestedTwice, _inside(nestedTwice)),
          (inlineTicks, _inside(inlineTicks)),
          (tildesOutside, _inside(tildesOutside)),
          (tildesInside, _inside(tildesInside)),
        ]) {
          await tester.pumpWidget(themed(AgentMarkdown(text, typed: typed)));
          expect(drawn(tester), ['code: $code'], reason: text);
        }
      });

      testWidgets('$whose nested block in a list draws as one block', (
        tester,
      ) async {
        await tester.pumpWidget(
          themed(AgentMarkdown(nestedInList, typed: typed)),
        );
        expect(drawn(tester), ['code: Notes:\n```go\nmix(a, b)\n```\nRest.']);
      });

      testWidgets('$whose bare block in a bare block, and a line of four '
          'backticks, draw as CommonMark reads them', (tester) async {
        await tester.pumpWidget(
          themed(AgentMarkdown(nestedBare, typed: typed)),
        );
        expect(drawn(tester), ['code: The recipe:', 'code: Knead well.']);
        await tester.pumpWidget(themed(AgentMarkdown(fourTicks, typed: typed)));
        expect(drawn(tester), ['code: A fence looks like', 'code: ']);
      });
    }

    testWidgets("the block's Copy gives its text as written, inner fences "
        'and all', (tester) async {
      await tester.pumpWidget(themed(const AgentMarkdown(nestedWithLanguage)));
      final copied = clipboardCopies(tester);
      await tester.tap(find.byTooltip('Copy'));
      await tester.pump();
      expect(copied, [_inside(nestedWithLanguage)]);
      await tester.pump(const Duration(seconds: 2)); // its Copied ends
    });

    testWidgets("an agent's nested block streaming in is one open block", (
      tester,
    ) async {
      await tester.pumpWidget(
        themed(
          const AgentMarkdown(
            '```\nThe oven:\n```go\nbake()\n```\nThen',
            live: true,
          ),
        ),
      );
      final b = tester.widget<CodeBlockView>(find.byType(CodeBlockView));
      expect(b.code, 'The oven:\n```go\nbake()\n```\nThen');
      expect(b.open, isTrue);
    });

    for (final b in Brightness.values) {
      testWidgets('a nested block, the golden, ${b.name}', (tester) async {
        final tokens = b == Brightness.dark ? Tokens.dark : Tokens.light;
        await tester.pumpWidget(
          themed(
            tokens: tokens,
            banner: false,
            Center(
              child: SizedBox(
                width: 420,
                child: RepaintBoundary(
                  key: const ValueKey('golden'),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // On a user message's band, as the transcript has it.
                        ColoredBox(
                          color: tokens.userBand,
                          child: const Padding(
                            padding: EdgeInsets.all(12),
                            child: AgentMarkdown(
                              'Why?\n$nestedWithLanguage',
                              typed: true,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const AgentMarkdown(nestedWithLanguage),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await expectLater(
          find.byKey(const ValueKey('golden')),
          matchesGoldenFile('goldens/fences_nested_${b.name}.png'),
        );
      }, variant: onMac);
    }
  });
}

/// What's between [text]'s first and last lines, its fences.
String _inside(String text) {
  final lines = text.split('\n');
  return lines.sublist(1, lines.length - 1).join('\n');
}
