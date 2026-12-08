import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/flutter_ui.dart';
import 'package:markdown_view/markdown_view.dart';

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

Future<void> _pump(WidgetTester tester, Widget markdown) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: SelectionArea(child: SingleChildScrollView(child: markdown)),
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

void main() {
  testWidgets('a finished body is marked whole with its text and choices, '
      'and each thing not prose with its element', (tester) async {
    const text =
        '# Garden notes\n\n'
        'Open `lib/src/a.dart` or see [the plan](https://example.com/plan).\n\n'
        '![a fern](https://example.com/fern.png)\n\n'
        '<img src="https://example.com/moss.png" alt="moss">\n\n'
        '```sh\n\tdig --deep\n```\n';
    await _pump(
      tester,
      StreamingMarkdown(
        text,
        style: _style,
        streaming: false,
        files: const {'lib/src/a.dart': '/w/lib/src/a.dart'},
        onTapFile: (_) {},
        headingMark: (level, text) => const SizedBox(width: 4, height: 4),
        linkBuilder: (context, href, text, style) =>
            const SizedBox(width: 20, height: 10),
        imageBuilder: (uri, alt) => const SizedBox(width: 30, height: 30),
      ),
    );
    final source = _all<RenderMarkdownSource>(tester).single;
    expect(source.kind, MarkdownSourceKind.whole);
    expect(source.data, text);
    expect(
      source.config,
      const MarkdownConfig(
        files: {'lib/src/a.dart'},
        headingMarks: true,
        chips: true,
      ),
    );

    final atoms = _all<RenderMarkdownAtom>(tester);
    expect(atoms.map((a) => a.element.tag), [
      'heading-mark',
      'code',
      'code',
      'code',
      'a',
      'img',
      'htmlimg',
      'pre',
    ]);
    // A path's pieces, one widget span each, share the one element.
    expect(atoms[1].element, same(atoms[2].element));
    expect(atoms[2].element, same(atoms[3].element));
    expect(atoms[1].element.textContent, 'lib/src/a.dart');
    expect(atoms[5].element.attributes, {
      'src': 'https://example.com/fern.png',
      'alt': 'a fern',
      'title': '',
    });
    expect(atoms[6].element.attributes['alt'], 'moss');

    // The code as written, tabs too; it shows them as spaces.
    final code = _all<RenderMarkdownCodeText>(tester).single;
    expect(code.code, '\tdig --deep');
    expect(find.text('    dig --deep', findRichText: true), findsOneWidget);
  });

  testWidgets('a body streaming in is marked in its pieces and its healed '
      'tail, the caret an atom', (tester) async {
    const text =
        'First thought, finished.\n\n'
        'Second thought, finished.\n\n'
        'Still typing';
    await _pump(
      tester,
      const StreamingMarkdown(
        text,
        style: _style,
        caret: SizedBox(width: 2, height: 10),
      ),
    );
    final sources = _all<RenderMarkdownSource>(tester);
    expect(sources.map((s) => s.kind), [
      MarkdownSourceKind.piece,
      MarkdownSourceKind.tail,
    ]);
    expect(sources.first.data, startsWith('First thought, finished.\n\n'));
    expect(sources.last.data, contains('Still typing'));
    expect(sources.every((s) => s.config.streaming), isTrue);
    expect(_all<RenderMarkdownAtom>(tester).single.element.tag, 'streamcaret');

    // An open fence: the tail holds heal's mark, the code its text.
    await _pump(
      tester,
      const StreamingMarkdown('Run this:\n\n```\necho one\n', style: _style),
    );
    final tail = _all<RenderMarkdownSource>(tester).last;
    expect(tail.kind, MarkdownSourceKind.tail);
    expect(tail.data, contains(openMark));
    expect(_all<RenderMarkdownCodeText>(tester).single.code, 'echo one');
  });

  testWidgets("an image's alt text is a run of its own, not its line's text", (
    tester,
  ) async {
    await _pump(
      tester,
      const StreamingMarkdown(
        'A sketch ![the shed](https://example.com/shed.png) of it.',
        style: _style,
        streaming: false,
      ),
    );
    final alt = find.text('[image: the shed]');
    expect(alt, findsOneWidget);
    expect(
      find.ancestor(of: alt, matching: find.byType(MarkdownAtom)),
      findsOneWidget,
    );
    final texts = _all<RenderParagraph>(tester)
        .map((p) => p.text.toPlainText())
        .toList();
    expect(texts, ['A sketch ', '[image: the shed]', ' of it.']);
  });
}
