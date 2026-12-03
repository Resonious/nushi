import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/flutter_ui.dart';
import 'package:markdown_view/markdown_view.dart';

void main() {
  testWidgets('typed text keeps its line breaks and shows HTML as text', (
    tester,
  ) async {
    const style = MarkdownStyle(
      body: TextStyle(),
      code: TextStyle(),
      codeBackground: Colors.white,
      codeRadius: 6,
      border: Colors.grey,
      muted: Colors.grey,
      link: Colors.blue,
      highlight: _plain,
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: StreamingMarkdown(
          'one\ntwo **bold** <b>x</b>',
          style: style,
          streaming: false,
          lineBreaks: true,
        ),
      ),
    );
    final text = tester
        .widgetList<RichText>(find.byType(RichText))
        .map((t) => t.text.toPlainText())
        .join();
    expect(text, 'one\ntwo bold <b>x</b>');
  });

  testWidgets('an HTML block shows as the text it is, line by line', (
    tester,
  ) async {
    const style = MarkdownStyle(
      body: TextStyle(),
      code: TextStyle(),
      codeBackground: Colors.white,
      codeRadius: 6,
      border: Colors.grey,
      muted: Colors.grey,
      link: Colors.blue,
      highlight: _plain,
    );
    // An MCP result wrapped in a tag, and a long one Claude Code saved.
    await tester.pumpWidget(
      const MaterialApp(
        home: StreamingMarkdown(
          '<result>\nfound **1**\n</result>\n\n'
          '<persisted-output>\nOutput too large (141.7KB).\n\n'
          'Preview (first 2KB):\n</persisted-output>',
          style: style,
          streaming: false,
        ),
      ),
    );
    final text = tester
        .widgetList<RichText>(find.byType(RichText))
        .map((t) => t.text.toPlainText())
        .join('|');
    expect(text.split('|'), [
      '<result>\nfound **1**\n</result>',
      '<persisted-output>\nOutput too large (141.7KB).',
      'Preview (first 2KB): </persisted-output>',
    ]);
  });

  testWidgets("a task list's boxes show", (tester) async {
    const style = MarkdownStyle(
      body: TextStyle(),
      code: TextStyle(),
      codeBackground: Colors.white,
      codeRadius: 6,
      border: Colors.grey,
      muted: Colors.grey,
      link: Colors.blue,
      highlight: _plain,
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: StreamingMarkdown(
          '- [x] done\n- [ ] not yet',
          style: style,
          streaming: false,
        ),
      ),
    );
    expect(find.text('☑'), findsOneWidget);
    expect(find.text('☐'), findsOneWidget);
  });

  testWidgets('a selection shows through inline code', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: StreamingMarkdown(
          'run `make check` now',
          style: MarkdownStyle(
            body: TextStyle(),
            code: TextStyle(),
            codeBackground: Colors.white,
            codeRadius: 6,
            border: Colors.grey,
            muted: Colors.grey,
            link: Colors.blue,
            highlight: _plain,
          ),
          streaming: false,
        ),
      ),
    );
    TextStyle? code;
    for (final t in tester.widgetList<RichText>(find.byType(RichText))) {
      t.text.visitChildren((span) {
        if (span is TextSpan && span.text == 'make check') code = span.style;
        return true;
      });
    }
    // Painted over the selection, an opaque background would hide it.
    expect(code?.backgroundColor?.a, lessThan(0.2));
  });

  testWidgets('bold stands out of semibold text; inline code takes its '
      'own tint and color', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: StreamingMarkdown(
          'a **b** `c`',
          style: MarkdownStyle(
            body: TextStyle(fontWeight: FontWeight.w600),
            code: TextStyle(),
            codeBackground: Colors.white,
            codeRadius: 6,
            inlineCode: Color(0x14112233),
            inlineCodeColor: Color(0xFFAA5500),
            border: Colors.grey,
            muted: Colors.grey,
            link: Colors.blue,
            highlight: _plain,
          ),
          streaming: false,
        ),
      ),
    );
    final styles = <String, TextStyle?>{};
    for (final t in tester.widgetList<RichText>(find.byType(RichText))) {
      t.text.visitChildren((span) {
        if (span is TextSpan && span.text != null) {
          styles[span.text!] = span.style;
        }
        return true;
      });
    }
    expect(styles['b']?.fontWeight, FontWeight.w800);
    expect(styles['c']?.backgroundColor, const Color(0x14112233));
    expect(styles['c']?.color, const Color(0xFFAA5500));
  });

  testWidgets('a code block of its own, told whether it is still open', (
    tester,
  ) async {
    const style = MarkdownStyle(
      body: TextStyle(),
      code: TextStyle(),
      codeBackground: Colors.white,
      codeRadius: 6,
      border: Colors.grey,
      muted: Colors.grey,
      link: Colors.blue,
      highlight: _plain,
    );
    final seen = <(String, String, bool)>[];
    Widget md(String text, {bool streaming = true}) => MaterialApp(
      home: StreamingMarkdown(
        text,
        style: style,
        streaming: streaming,
        codeBlock: (language, code, {required open}) {
          seen.add((language, code, open));
          return language == 'mermaid' ? Text('diagram $open') : null;
        },
      ),
    );
    await tester.pumpWidget(md('```go\nx\n```\n\n```mermaid\ngraph TD\nA'));
    expect(seen, [('go', 'x', false), ('mermaid', 'graph TD\nA', true)]);
    expect(find.text('diagram true'), findsOneWidget);
    expect(find.text('x'), findsOneWidget); // the usual block
    seen.clear();
    await tester.pumpWidget(md('```\ny'));
    expect(seen, [('', 'y', true)]);
    await tester.pumpWidget(md('```mermaid\ngraph TD\nA\n```'));
    expect(find.text('diagram false'), findsOneWidget);
    await tester.pumpWidget(md('```mermaid\ngraph TD', streaming: false));
    expect(find.text('diagram false'), findsOneWidget);
  });
}

TextSpan? _plain(String language, String code, TextStyle style) => null;
