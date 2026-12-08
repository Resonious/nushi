import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/flutter_ui.dart';
import 'package:markdown_view/markdown_view.dart';
import 'package:markdown_view/src/copy/match.dart';
import 'package:markdown_view/src/copy/slots.dart';

// The fidelity canary: the slot model reads a parse as
// flutter_markdown_plus draws it. A body of every kind of Markdown is
// drawn finished and at every few characters as it streams in, with
// every extra on, and each selectable paragraph must show its slot. It
// fails when an upgrade changes how the builder lays out text.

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

const _corpus = r'''
# Garden *log*

Some *soft* and **bold** words, `inline code`, ~~struck~~, a [link](https://example.com/a "Title") and _under_.
A soft break here,
then a hard one\
and another. Escapes: \*not em\*, &amp; an entity, &copy; and <b>inline html</b>.

Setext heading
--------------

- First item with `lib/src/a.dart` and notes.md
- Second item
  1. Nested one
  2. Nested two

     Loose paragraph in an item.
- [ ] Task open
- [x] Task done

3. Three
4. Four

> A quote with a list:
> - quoted item
>
> > nested quote

| Name | Size | Note |
|:-----|-----:|:----:|
| leaf | 2 | `code` |
| stem |  | **wide** text |

---

![fern](https://example.com/fern.png) and ![chart](diagram.svg "Chart") in a line.

![lone](https://example.com/lone.png)

<img src="https://example.com/moss.png" alt="moss" width="40">

<details>
<summary>More</summary>
</details>

See https://example.com/auto, <https://example.com/angle> and [the pull](https://github.com/acme/tools/pull/12) or [empty]().

```sh
	tabbed --line
echo two
```

    indented code

```mermaid
graph TD; A-->B
```

````md
```js
let nested = 1;
```
````

A [](https://example.com/nothing) link with no text, and [**bold `code`** link](https://example.com/b).

Footnote here.[^one] And text after.

[^one]: The note text.
''';

Widget _markdown(
  String text, {
  required bool streaming,
  bool lineBreaks = false,
  List<FreshRun> fresh = const [],
}) => StreamingMarkdown(
  text,
  style: _style,
  streaming: streaming,
  lineBreaks: lineBreaks,
  fresh: fresh,
  caret: const SizedBox(width: 2, height: 12),
  files: const {'lib/src/a.dart': '/w/lib/src/a.dart', 'notes.md': '/w/n.md'},
  onTapFile: (_) {},
  headingMark: (level, text) => const SizedBox(width: 6, height: 6),
  // A pull request's address is a chip with a label; other links stay
  // text.
  linkBuilder: (context, href, text, style) =>
      href.contains('/pull/') ? const Text('acme/tools #12') : null,
  imageBuilder: (uri, alt) => uri.path.endsWith('.png')
      ? const SizedBox(width: 40, height: 20)
      : Text('[image: ${alt ?? uri}]'),
  codeBlock: (language, code, {required open}) => language == 'mermaid'
      ? Column(
          children: [
            const Text('Drawing the diagram…'),
            CodeBlockView(
              language: language,
              code: code,
              style: _style,
            ).codeText(code),
          ],
        )
      : null,
);

Future<void> _pump(WidgetTester tester, Widget markdown) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: SelectionArea(
        child: SingleChildScrollView(
          child: SizedBox(width: 360, child: markdown),
        ),
      ),
    ),
  ),
);

/// Every body on screen shows its slots; [what] names the case.
void _expectMatched(WidgetTester tester, String what) {
  final sources = <RenderMarkdownSource>[];
  void visit(RenderObject o) {
    if (o is RenderMarkdownSource) sources.add(o);
    o.visitChildren(visit);
  }

  visit(tester.renderObject(find.byType(MaterialApp)));
  expect(sources, isNotEmpty, reason: what);
  for (final source in sources) {
    final slots = slotsOf(source.data, source.config);
    expect(
      matchSlots(source, slots),
      isNotNull,
      reason: '$what, ${source.kind.name} body:\n${_dump(source, slots)}',
    );
  }
}

/// What [source] shows beside its slots, to see where they part.
String _dump(RenderMarkdownSource source, List<Slot> slots) {
  final shown = <String>[];
  void visit(RenderObject o) {
    if (o is RenderMarkdownAtom) return shown.add('[${o.element.tag}]');
    if (o is RenderParagraph) {
      if (o.registrar != null) shown.add(o.text.toPlainText());
      return;
    }
    o.visitChildren(visit);
  }

  source.visitChildren(visit);
  final want = [
    for (final s in slots)
      if (s is AtomSlot) '[${s.element.tag}]' else s.shown,
  ];
  String at(List<String> list, int i) => i < list.length ? list[i] : '-';
  return [
    for (var i = 0; i < shown.length || i < want.length; i++)
      '${at(shown, i)}  |  ${at(want, i)}',
  ].join('\n');
}

void main() {
  testWidgets('a finished body shows its slots, line breaks joined or kept', (
    tester,
  ) async {
    await _pump(tester, _markdown(_corpus, streaming: false));
    _expectMatched(tester, 'finished');
    await _pump(tester, _markdown(_corpus, streaming: false, lineBreaks: true));
    _expectMatched(tester, 'finished, line breaks kept');
  });

  testWidgets('a body streaming in shows its slots at every few characters, '
      'its pieces and its healed tail, caret and fresh runs', (tester) async {
    for (var end = 1; end <= _corpus.length; end += 7) {
      final text = _corpus.substring(0, end);
      await _pump(
        tester,
        _markdown(
          text,
          streaming: true,
          fresh: [(start: end - 4 < 0 ? 0 : end - 4, end: end, opacity: .5)],
        ),
      );
      _expectMatched(tester, 'streamed to $end');
    }
  });
}
