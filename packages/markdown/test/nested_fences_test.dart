import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/flutter_ui.dart';
import 'package:markdown_view/markdown_view.dart';
import 'package:markdown_view/src/nested_fences.dart'
    show debugNestedFenceLines;

// Blocks written inside blocks with fences of one length (ADR 0155): read
// as nested, by a pass that lengthens the outer block's fences before the
// text is parsed, and only where CommonMark's reading can't be what was
// meant.

/// [text] as the pass gives it to the parser.
String _nested(String text, {bool streaming = false}) =>
    widen(text, widenedFences(text, streaming: streaming)).$1;

const _style = MarkdownStyle(
  body: TextStyle(fontSize: 12),
  code: TextStyle(fontSize: 12),
  codeBackground: Colors.black,
  codeRadius: 6,
  border: Colors.grey,
  muted: Colors.grey,
  link: Colors.blue,
  highlight: _plain,
);

TextSpan? _plain(String language, String code, TextStyle style) => null;

void main() {
  group('the pass', () {
    test('lengthens an outer block around a block with a language', () {
      const text =
          'Look:\n```\nThe oven:\n```go\nbake()\n```\nThen cool.\n```\nAfter.';
      expect(
        _nested(text),
        'Look:\n````\nThe oven:\n```go\nbake()\n```\nThen cool.\n````\nAfter.',
      );
    });

    test("keeps the outer fence's language and indent", () {
      expect(
        _nested('- Step:\n  ```md\n  ```go\n  x\n  ```\n  ```'),
        '- Step:\n  ````md\n  ```go\n  x\n  ```\n  ````',
      );
    });

    test('two inner blocks, and one inside another', () {
      expect(
        _nested('```\n```go\na\n```\n```css\nb\n```\n```'),
        '````\n```go\na\n```\n```css\nb\n```\n````',
      );
      expect(
        _nested('```\n```md\n```go\na\n```\n```\n```'),
        '````\n```md\n```go\na\n```\n```\n````',
      );
    });

    test('tildes inside tildes', () {
      expect(
        _nested('~~~\n~~~yaml\ntrays: 4\n~~~\n~~~'),
        '~~~~\n~~~yaml\ntrays: 4\n~~~\n~~~~',
      );
    });

    test('a closing fence longer than needed stays as written', () {
      expect(
        _nested('```\n```go\nx\n```\n``````'),
        '````\n```go\nx\n```\n``````',
      );
    });

    test('leaves what CommonMark reads as meant', () {
      for (final text in [
        'no fence at all',
        '```go\na\n```\n\nThen:\n\n```py\nb\n```',
        '````\n```go\nx\n```\n````',
        '~~~\n```go\nx\n```\n~~~',
        '```\n~~~go\nx\n~~~\n```',
        '```\n`inline` and ``two``\n```',
        // A bare block inside a bare block: the end of the outer one
        // can't be told from the inner one's.
        '```\nThe recipe:\n```\nflour\n```\nKnead.\n```',
        // A line of four backticks: a fence that closes, as written.
        '```\nA fence:\n````\nthis.\n```',
        // An opener with a language that this reading never closes.
        '```\n```go\n```',
        '```\n```go\nx\n```\nmore',
      ]) {
        expect(widenedFences(text), isEmpty, reason: text);
        expect(_nested(text), same(text), reason: text);
      }
    });

    test('while streaming, an open block with one inside gets a longer '
        'opening fence', () {
      expect(_nested('```\n```go\nx\n', streaming: true), '````\n```go\nx\n');
      expect(
        _nested('```\n```go\nx\n```\nThen', streaming: true),
        '````\n```go\nx\n```\nThen',
      );
      expect(_nested('```\n```go\nx\n'), '```\n```go\nx\n');
    });

    test('offsets move past each lengthened fence', () {
      final (text, shifts) = widen(
        '```\n```go\nx\n```\n```\nend',
        widenedFences('```\n```go\nx\n```\n```\nend'),
      );
      expect(text, '````\n```go\nx\n```\n````\nend');
      expect(shifted(0, shifts), 0);
      expect(shifted(4, shifts), 5);
      expect(shifted(20, shifts), 22);
    });

    test('reads no line of text without a fence, one pass otherwise', () {
      final prose = List.filled(
        2000,
        'Knead the dough until smooth.',
      ).join('\n');
      debugNestedFenceLines = 0;
      expect(widenedFences(prose), isEmpty);
      expect(debugNestedFenceLines, 0);
      final code = '$prose\n```\n```go\nx\n```\n```';
      widenedFences(code);
      expect(debugNestedFenceLines, '\n'.allMatches(code).length + 1);
    });
  });

  group('the view', () {
    Widget view(String text, {bool streaming = false}) => MaterialApp(
      home: Scaffold(
        body: StreamingMarkdown(text, style: _style, streaming: streaming),
      ),
    );

    testWidgets('draws the outer block whole, inner fences as written', (
      tester,
    ) async {
      await tester.pumpWidget(
        view('```\nThe oven:\n```go\nx\n```\nCool.\n```'),
      );
      final blocks = tester.widgetList<CodeBlockView>(
        find.byType(CodeBlockView),
      );
      expect(
        [for (final b in blocks) b.code],
        ['The oven:\n```go\nx\n```\nCool.'],
      );
    });

    testWidgets('reads each text once, however often it is built', (
      tester,
    ) async {
      const text = '```\n```go\nx\n```\n```';
      debugNestedFenceLines = 0;
      for (var i = 0; i < 5; i++) {
        await tester.pumpWidget(view(text));
      }
      expect(debugNestedFenceLines, 5);
      debugNestedFenceLines = 0;
      for (var i = 0; i < 5; i++) {
        await tester.pumpWidget(view('Plain prose, rebuilt.'));
      }
      expect(debugNestedFenceLines, 0);
    });

    testWidgets('a nested block streaming in stays one block', (tester) async {
      for (final text in [
        '```\nThe oven:\n```go\nx\n',
        '```\nThe oven:\n```go\nx\n```\nThen cool.\n\nServe.',
      ]) {
        await tester.pumpWidget(view(text, streaming: true));
        final blocks = tester.widgetList<CodeBlockView>(
          find.byType(CodeBlockView),
        );
        expect(blocks.length, 1, reason: text);
        expect(blocks.single.open, isTrue, reason: text);
      }
    });

    testWidgets('streamed a character at a time, it is one block throughout', (
      tester,
    ) async {
      const text =
          'Here:\n\n```\nThe oven:\n```go\nbake()\n```\nThen cool.\n\n'
          'Serve warm.\n```\n\nDone.';
      final key = GlobalKey();
      for (var end = 'Here:\n\n```\n'.length; end <= text.length; end++) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StreamingMarkdown(
                text.substring(0, end),
                key: key,
                style: _style,
              ),
            ),
          ),
        );
        expect(find.byType(CodeBlockView), findsOneWidget, reason: '$end');
      }
      expect(
        tester.widget<CodeBlockView>(find.byType(CodeBlockView)).code,
        'The oven:\n```go\nbake()\n```\nThen cool.\n\nServe warm.',
      );
    });
  });
}
