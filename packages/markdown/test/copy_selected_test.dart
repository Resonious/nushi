import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/flutter_ui.dart';
import 'package:markdown_view/markdown_view.dart';

// What a selection over drawn Markdown copies as Markdown: the bodies
// holding its ends matched to their parse, those between copied as the
// text they were built from, and a body that doesn't match left to be
// copied as shown, with a log line holding none of its text.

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

Widget _finished(String text) =>
    StreamingMarkdown(text, style: _style, streaming: false);

/// The selection's delegate, under the area [_pump] puts up.
late SelectionContainerDelegate _root;

Future<void> _pump(WidgetTester tester, List<Widget> bodies) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SelectionArea(
            child: Builder(
              builder: (context) {
                _root =
                    SelectionContainer.maybeOf(context)!
                        as SelectionContainerDelegate;
                return SingleChildScrollView(
                  child: SizedBox(
                    width: 500,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final b in bodies) ...[
                          b,
                          const SizedBox(height: 12),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

/// The render objects of type [T] under the app, in paint order.
List<T> _all<T extends RenderObject>(WidgetTester tester) {
  final found = <T>[];
  void visit(RenderObject o) {
    if (o is T) found.add(o);
    o.visitChildren(visit);
  }

  visit(tester.renderObject(find.byType(MaterialApp)));
  return found;
}

/// The global box of [word]'s first character, or its last with [last],
/// in the first selectable paragraph that shows it.
Rect _glyph(WidgetTester tester, String word, {bool last = false}) {
  final p = _all<RenderParagraph>(tester).firstWhere(
    (p) => p.registrar != null && p.text.toPlainText().contains(word),
    orElse: () => throw StateError('"$word" is not shown'),
  );
  final i = p.text.toPlainText().indexOf(word) + (last ? word.length - 1 : 0);
  final box = p
      .getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1))
      .first
      .toRect();
  return MatrixUtils.transformRect(p.getTransformTo(null), box);
}

/// Selects from [from]'s first character to [to]'s last, both taken.
Future<void> _select(WidgetTester tester, String from, String to) async {
  final a = _glyph(tester, from);
  final b = _glyph(tester, to, last: true);
  _root
    ..dispatchSelectionEvent(const ClearSelectionEvent())
    ..dispatchSelectionEvent(
      SelectionEdgeUpdateEvent.forStart(
        globalPosition: Offset(a.left + .5, a.center.dy),
      ),
    )
    ..dispatchSelectionEvent(
      SelectionEdgeUpdateEvent.forEnd(
        globalPosition: Offset(b.right - .5, b.center.dy),
      ),
    );
  await tester.pump();
}

/// What the selection copies as Markdown: each body's part, a blank line
/// between two.
String _copy(WidgetTester tester, {CopyLog? log}) {
  final sources = _all<RenderMarkdownSource>(tester);
  final holds = sources.map(holdsSelection).toList();
  return [
    for (final (i, s) in sources.indexed)
      selectedMarkdown(
            s,
            before: holds.take(i).any((h) => h),
            after: holds.skip(i + 1).any((h) => h),
            log: log,
          ) ??
          '<as shown>',
  ].where((s) => s.isNotEmpty).join('\n\n');
}

void main() {
  testWidgets('a list item: with its bullet, from its first word, inside a '
      'code span', (tester) async {
    await _pump(tester, [
      _finished(
        '- Run **the linter** with `FAST=1` set, then `make test`.\n'
        '- Then rest.',
      ),
    ]);
    await _select(tester, '•', 'test.');
    expect(
      _copy(tester),
      '- Run **the linter** with `FAST=1` set, then `make test`.',
    );
    await _select(tester, 'Run', 'test.');
    expect(
      _copy(tester),
      'Run **the linter** with `FAST=1` set, then `make test`.',
    );
    await _select(tester, 'FAST', '=1');
    expect(_copy(tester), 'FAST=1');
    await _select(tester, 'linter', 'with');
    expect(_copy(tester), '**linter** with');
  });

  testWidgets('a code block: its code bare from inside, its tabs as '
      'written; fenced when the selection reaches out', (tester) async {
    await _pump(tester, [
      _finished('Before the block.\n\n```sh\n\tdig --deep\necho two\n```\n'),
    ]);
    await _select(tester, 'dig', 'two');
    expect(_copy(tester), 'dig --deep\necho two');
    await _select(tester, 'Before', 'two');
    expect(
      _copy(tester),
      'Before the block.\n\n```sh\n\tdig --deep\necho two\n```',
    );
  });

  testWidgets('bodies between the ends copy their text unparsed, as '
      'written', (tester) async {
    await _pump(tester, [
      _finished('First *body* here.'),
      _finished('* starred item\n\n__under__ words'),
      _finished('Last `body` here.'),
    ]);
    await _select(tester, 'body', 'Last');
    copyParses = 0;
    expect(
      _copy(tester),
      '*body* here.\n\n* starred item\n\n__under__ words\n\nLast',
    );
    expect(copyParses, 2, reason: 'the middle body is never parsed');
  });

  testWidgets('a typed body between the ends keeps its line breaks as hard '
      'breaks', (tester) async {
    await _pump(tester, [
      _finished('First *body* here.'),
      const StreamingMarkdown(
        'one typed line\n**two** typed\n\n```\nkept\ncode\n```',
        style: _style,
        streaming: false,
        lineBreaks: true,
      ),
      _finished('Last `body` here.'),
    ]);
    await _select(tester, 'body', 'Last');
    expect(
      _copy(tester),
      '*body* here.\n\none typed line\\\n**two** typed\n\n```\nkept\ncode\n```'
      '\n\nLast',
    );
  });

  testWidgets('a chip selected alone is its address; a linked file reaching '
      'out keeps its code span', (tester) async {
    await _pump(tester, [
      StreamingMarkdown(
        'Open `lib/src/a.dart` now, see '
        '[the pull](https://example.com/acme/tools/pull/12).',
        style: _style,
        streaming: false,
        files: const {'lib/src/a.dart': '/w/lib/src/a.dart'},
        onTapFile: (_) {},
        linkBuilder: (context, href, text, style) =>
            href.contains('/pull/') ? const Text('acme/tools #12') : null,
      ),
    ]);
    await _select(tester, 'acme', '#12');
    expect(_copy(tester), 'https://example.com/acme/tools/pull/12');
    await _select(tester, 'Open', 'now');
    expect(_copy(tester), 'Open `lib/src/a.dart` now');
    await _select(tester, 'see', '#12');
    expect(
      _copy(tester),
      'see [the pull](https://example.com/acme/tools/pull/12)',
    );
  });

  testWidgets('a diagram: its code bare, its words alone the whole block', (
    tester,
  ) async {
    await _pump(tester, [
      StreamingMarkdown(
        '```mermaid\ngraph TD; A-->B\n```\n',
        style: _style,
        streaming: false,
        codeBlock: (language, code, {required open}) => Column(
          children: [
            const Text('Drawing the diagram'),
            CodeBlockView(
              language: language,
              code: code,
              style: _style,
            ).codeText(code),
          ],
        ),
      ),
    ]);
    await _select(tester, 'graph', 'B');
    expect(_copy(tester), 'graph TD; A-->B');
    await _select(tester, 'Drawing', 'diagram');
    expect(_copy(tester), '```mermaid\ngraph TD; A-->B\n```');
    await _select(tester, 'Drawing', 'TD;');
    expect(_copy(tester), '```mermaid\ngraph TD;\n```');
  });

  testWidgets('a live message: its finished pieces and its tail, the open '
      'fence closed and heal’s mark gone', (tester) async {
    const said = 'Alpha one.\n\nBeta two.\n\nGamma three.\n\n```py\nprint(1)';
    // Fed a part at a time, so its finished blocks are cut into pieces.
    for (final end in [12, 23, 37, said.length]) {
      await _pump(tester, [
        StreamingMarkdown(said.substring(0, end), style: _style),
        _finished('Below it.'),
      ]);
    }
    final kinds = _all<RenderMarkdownSource>(tester).map((s) => s.kind.name);
    expect(kinds, ['piece', 'piece', 'piece', 'tail', 'whole']);

    await _select(tester, 'one', 'print(1)');
    expect(
      _copy(tester),
      'one.\n\nBeta two.\n\nGamma three.\n\n```py\nprint(1)\n```',
    );
    // Between the ends, the tail is written from its parse all the same.
    await _select(tester, 'Gamma', 'Below');
    final copied = _copy(tester);
    expect(copied, 'Gamma three.\n\n```py\nprint(1)\n```\n\nBelow');
    expect(copied, isNot(contains(openMark)));
  });

  testWidgets('a body whose paragraphs don’t show its parse is left as '
      'shown, and logged without its text', (tester) async {
    await _pump(tester, [
      const MarkdownSource(
        data: 'Other words entirely.',
        config: MarkdownConfig(),
        kind: MarkdownSourceKind.whole,
        child: Text('Shown words here.'),
      ),
    ]);
    await _select(tester, 'Shown', 'here.');
    final lines = <(String, Map<String, String>)>[];
    expect(
      _copy(tester, log: (m, attrs) => lines.add((m, attrs))),
      '<as shown>',
    );
    final (message, attrs) = lines.single;
    expect(message, 'copy as Markdown fell back to as shown');
    expect(attrs['kind'], 'whole');
    for (final v in [message, ...attrs.keys, ...attrs.values]) {
      expect(v, isNot(contains('words')));
    }
  });
}
