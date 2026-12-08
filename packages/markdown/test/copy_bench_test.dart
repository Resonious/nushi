import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/flutter_ui.dart';
import 'package:markdown_view/markdown_view.dart';

// What a copy as Markdown costs, to read, not to check: one body of
// 1,000 and one of 10,000 lines of mixed Markdown, drawn, selected end to
// end and copied (one parse, the match, the write and its round trips).
// The targets are 20 ms and 250 ms on a Mac. A test's debug build is
// slower than a release one. It asserts nothing about time, and runs only
// with NUSHI_COPY_BENCH set:
//
//   NUSHI_COPY_BENCH=1 flutter test test/copy_bench_test.dart

final bool _skip = !Platform.environment.containsKey('NUSHI_COPY_BENCH');

const _style = MarkdownStyle(
  body: TextStyle(fontSize: 13.5, height: 1.5),
  code: TextStyle(fontSize: 12.5),
  codeBackground: Colors.black12,
  codeRadius: 6,
  border: Colors.grey,
  muted: Colors.grey,
  link: Colors.blue,
  highlight: _plain,
);

TextSpan? _plain(String language, String code, TextStyle style) => null;

/// About [lines] lines of Markdown: a heading, paragraphs with inline
/// marks, a list, a code block and a table, over and over.
String _corpus(int lines) {
  const block = [
    '## Section',
    '',
    'Some *soft* and **bold** words with `code` and a [link](https://example.com/a).',
    'A second line of the same paragraph.',
    '',
    '- First item with `a.dart`',
    '- Second item',
    '  1. Nested one',
    '',
    '```sh',
    'echo one',
    'echo two',
    '```',
    '',
    '| Name | Size |',
    '|------|-----:|',
    '| leaf | 2 |',
    '',
  ];
  return [for (var i = 0; i < lines; i++) block[i % block.length]].join('\n');
}

/// Prints a line of the report.
// ignore: avoid_print
void _say(String line) => print(line);

void main() {
  for (final lines in [1000, 10000]) {
    testWidgets('a body of $lines lines selected whole', skip: _skip, (
      tester,
    ) async {
      late SelectionContainerDelegate root;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SelectionArea(
              child: Builder(
                builder: (context) {
                  root =
                      SelectionContainer.maybeOf(context)!
                          as SelectionContainerDelegate;
                  return SingleChildScrollView(
                    child: StreamingMarkdown(
                      _corpus(lines),
                      style: _style,
                      streaming: false,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      // The paragraphs join the selection a frame after they're laid out.
      await tester.pump();
      root.dispatchSelectionEvent(const SelectAllSelectionEvent());
      await tester.pump();
      RenderMarkdownSource? source;
      void visit(RenderObject o) {
        if (o is RenderMarkdownSource) source ??= o;
        o.visitChildren(visit);
      }

      visit(tester.renderObject(find.byType(StreamingMarkdown)));
      var best = 1 << 62;
      var chars = 0;
      for (var run = 0; run < 5; run++) {
        final w = Stopwatch()..start();
        final copied = selectedMarkdown(source!, before: false, after: false);
        w.stop();
        expect(copied, isNotNull, reason: 'matched');
        chars = copied!.length;
        expect(chars, greaterThan(lines * 10), reason: 'copied whole');
        if (w.elapsedMicroseconds < best) best = w.elapsedMicroseconds;
      }
      _say(
        '$lines lines: ${(best / 1000).toStringAsFixed(1)} ms, $chars chars',
      );
    });
  }
}
