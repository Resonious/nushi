import 'package:markdown_view/markdown_view.dart';

import 'copy_table.dart';

// The table test, part 3: code blocks and tables.

const _block = '''
Run this:

```sh
make build
\tmake test
```

Then wait.
''';

const _table = r'''
| Plant | Water | Note |
|:------|------:|:----:|
| fern | daily | **shade** |
| cactus | weekly | a \| b |
| moss | misty | `damp` |
''';

void main() {
  testRows([
    // Code blocks.
    row(
      'A code-only message selected in full: the bare code',
      '```sh\nmake build\nmake test\n```\n',
      '\n[[make build\nmake test]]\n',
      'make build\nmake test',
    ),
    row(
      'Inside a code block: the exact characters, tabs restored',
      _block,
      'make [[build\n\tmake]] test',
      'build\n\tmake',
    ),
    row(
      'A code block reaching out: fenced, with its language',
      _block,
      '[[Run this:\nmake build\n\tmake]] test',
      'Run this:\n\n```sh\nmake build\n\tmake\n```',
    ),
    row(
      'A code block crossed whole',
      _block,
      '[[Run this:\nmake build\n\tmake test\nThen wait.]]',
      'Run this:\n\n```sh\nmake build\n\tmake test\n```\n\nThen wait.',
    ),
    row(
      'An indented code block reaching out: a bare fence',
      'Before.\n\n    indented line\n',
      '[[Before.\nindented line]]',
      'Before.\n\n```\nindented line\n```',
    ),
    row(
      'Code holding a fence: a longer fence',
      '````md\n```sh\nls\n```\n````\n',
      '[[\n```sh\nls\n```\n]]',
      '````md\n```sh\nls\n```\n````',
    ),
    row(
      'Same-length nested fences, as widened when drawn',
      _widened('```md\n```sh\nls\n```\n```\n'),
      '[[\n```sh\nls\n```\n]]',
      '````md\n```sh\nls\n```\n````',
    ),
    row(
      'A live fence with no language: a bare fence, closed',
      heal('Now:\n\n```\nlet x = 1\n', markOpen: true),
      '[[Now:\nlet x = 1]]',
      'Now:\n\n```\nlet x = 1\n```',
      config: const MarkdownConfig(streaming: true),
    ),
    row(
      'A live fence with a language: closed, its mark left out',
      heal('```dart\nlet x = 1\n', markOpen: true),
      '[[\nlet x = 1\n]]',
      '```dart\nlet x = 1\n```',
      config: const MarkdownConfig(streaming: true),
    ),
    row(
      'Inside a live fence: the bare code',
      heal('```\nlet x = 1\n', markOpen: true),
      'let [[x = 1]]',
      'x = 1',
      config: const MarkdownConfig(streaming: true),
    ),
    row(
      "A diagram's code shown: inside it, the bare code",
      '```mermaid\ngraph TD\n  A --> B\n```\n',
      'graph TD\n[[  A --> B]]',
      '  A --> B',
    ),
    row(
      'Only a diagram picture: a mermaid block',
      '```mermaid\ngraph TD\n  A --> B\n```\n',
      '[[\ngraph TD\n  A --> B\n]]',
      '```mermaid\ngraph TD\n  A --> B\n```',
    ),
    row(
      'A code block in a list item, crossed',
      '- Run:\n\n  ```sh\n  make\n  ```\n- Done\n',
      '[[• Run:\nmake\n• Done]]',
      '- Run:\n\n  ```sh\n  make\n  ```\n\n- Done',
    ),
    // Tables.
    row(
      "Inside one cell: the cell's inline Markdown",
      _table,
      'fern\n[[daily]]\n',
      'daily',
    ),
    row(
      'Inside one cell, its bold reached out of',
      _table,
      'daily\n[[shade]]\ncactus',
      'shade',
    ),
    row(
      'Two cells of one row: joined, no table',
      _table,
      '[[fern\ndaily\nshade]]',
      'fern | daily | **shade**',
    ),
    row(
      'Part of two cells of one row',
      _table,
      'cac[[tus\nweek]]ly',
      'tus | week',
    ),
    row(
      'Cells of one row: a pipe in a cell escaped',
      _table,
      'weekly\n[[a | b]]\nmoss',
      'a | b',
    ),
    row(
      'Cells of one row: a pipe in a cell escaped when joined',
      _table,
      'cactus\n[[weekly\na | b]]\nmoss',
      r'weekly | a \| b',
    ),
    row(
      'Across rows: header, alignment, the touched rows whole',
      _table,
      'shade\ncac[[tus\nweekly\na | b\nmoss\nmi]]sty',
      '| Plant | Water | Note |\n'
          '| :--- | ---: | :---: |\n'
          r'| cactus | weekly | a \| b |'
          '\n'
          '| moss | misty | `damp` |',
    ),
    row(
      'Touching the header: a table',
      _table,
      '[[Plant\nWater]]\nNote',
      '| Plant | Water | Note |\n| :--- | ---: | :---: |',
    ),
    row(
      'A table crossed whole',
      '| A | B |\n|---|---|\n| 1 |  |\n\nAfter.',
      '[[A\nB\n1\n\nAfter.]]',
      '| A | B |\n| --- | --- |\n| 1 |  |\n\nAfter.',
    ),
  ]);
}

/// [text] with its nested fences widened, as a body parses it.
String _widened(String text) => widen(text, widenedFences(text)).$1;
