import 'package:markdown_view/markdown_view.dart';

import 'copy_table.dart';

// The table test, part 1: inline constructs, whitespace and escaping.

const _item = '- Run **the linter** with `FAST=1` set, then `make test`.';

const _files = MarkdownConfig(files: {'lib/src/a.dart', 'notes.md'});

void main() {
  testRows([
    // The reported case: a list item with bold text and code spans.
    row(
      'From the first word to the end',
      _item,
      '• [[Run the linter with FAST=1 set, then make test.]]',
      'Run **the linter** with `FAST=1` set, then `make test`.',
    ),
    row(
      'Inside one code span: the bare code',
      _item,
      'with [[FAST=1]] set',
      'FAST=1',
    ),
    row(
      'Trailing whitespace goes back outside',
      _item,
      'with [[FAST=1 ]]set',
      'FAST=1 ',
    ),
    row(
      'Leading whitespace goes back outside',
      _item,
      'then[[ make test]].',
      ' make test',
    ),
    // Plain text.
    row(
      'Plain text',
      'Water the ferns daily.',
      'Water [[the ferns]] daily.',
      'the ferns',
    ),
    // Inline code.
    row(
      'Code reaching out: backticks around the selected part',
      _item,
      '[[with FAST]]=1',
      'with `FAST`',
    ),
    row(
      'Code holding backticks: a longer run',
      'Run ``a `b` c`` now.',
      '[[Run a `b` c]] now.',
      'Run ``a `b` c``',
    ),
    row(
      'Code starting with a backtick: padded',
      'Type `` `x `` here.',
      '[[Type `x here]].',
      'Type `` `x `` here',
    ),
    // Emphasis and strike.
    row('A bold word double-clicked', _item, 'the [[linter]] with', 'linter'),
    row(
      'Bold reaching out',
      _item,
      'Run [[the linter with]] FAST',
      '**the linter** with',
    ),
    row(
      'Part of bold reaching out',
      _item,
      'the [[linter with]] FAST',
      '**linter** with',
    ),
    row(
      'Nested, inside the inner one',
      'Keep **dry *roots* well**.',
      'dry [[roots]] well',
      'roots',
    ),
    row(
      'Nested, inside the outer one only',
      'Keep **dry *roots* well**.',
      'Keep [[dry roots]] well',
      'dry *roots*',
    ),
    row(
      'Nested, reaching out of both',
      'Keep **dry *roots* well**.',
      '[[Keep dry roots well.]]',
      'Keep **dry *roots* well**.',
    ),
    row(
      'Underscores write as asterisks',
      'A _quiet_ pond.',
      '[[A quiet pond.]]',
      'A *quiet* pond.',
    ),
    row(
      'Strike reaching out',
      'It was ~~moss~~ lichen.',
      'was [[moss lichen]].',
      '~~moss~~ lichen',
    ),
    // Links.
    row(
      'A word in a link',
      'Read [the garden guide](https://example.com/guide "Guide") first.',
      'the [[garden]] guide',
      'garden',
    ),
    row(
      'A link reaching out, with its title',
      'Read [the garden guide](https://example.com/guide "Guide") first.',
      '[[Read the garden]] guide',
      'Read [the garden](https://example.com/guide "Guide")',
    ),
    row(
      'A link whose text is its address: bare',
      'See https://example.com/beds for beds.',
      '[[See https://example.com/beds for]] beds.',
      'See https://example.com/beds for',
    ),
    row(
      'An address with spaces, as the parse encodes it',
      'Open [the plan](<plans/spring beds.md>) now.',
      '[[Open the plan]] now.',
      'Open [the plan](plans/spring%20beds.md)',
    ),
    // Chips.
    row(
      'A chip alone: its address',
      'Merged [#12](https://github.com/acme/tools/pull/12) today.',
      'Merged [[#12]] today.',
      'https://github.com/acme/tools/pull/12',
      config: const MarkdownConfig(chips: true),
      chips: true,
      roundTrip: false,
    ),
    row(
      'A chip reaching out: a link',
      'Merged [#12](https://github.com/acme/tools/pull/12) today.',
      '[[Merged #]]12 today.',
      'Merged [#12](https://github.com/acme/tools/pull/12)',
      config: const MarkdownConfig(chips: true),
      chips: true,
    ),
    row(
      'A bare pull request address as a chip stays bare',
      'Merged https://github.com/acme/tools/pull/12 today.',
      '[[Merged https://github.com/acme/tools/pull/12 today.]]',
      'Merged https://github.com/acme/tools/pull/12 today.',
      config: const MarkdownConfig(chips: true),
      chips: true,
    ),
    row(
      'A link the app draws as text: a word in it',
      'Merged [the fix](https://example.com/fix) today.',
      'the [[fix]] today',
      'fix',
      config: const MarkdownConfig(chips: true),
    ),
    // File links.
    row(
      'A linked path in plain text, alone: bare',
      'Edit notes.md first.',
      'Edit [[\u{FFFC}]] first.',
      'notes.md',
      config: _files,
    ),
    row(
      'A linked path in plain text, reaching out: bare',
      'Edit notes.md first.',
      '[[Edit \u{FFFC}]] first.',
      'Edit notes.md',
      config: _files,
    ),
    row(
      'A linked path in a code span, alone: bare',
      'Open `lib/src/a.dart` now.',
      'Open [[\u{FFFC}\u{FFFC}]]\u{FFFC} now.',
      'lib/src/a.dart',
      config: _files,
    ),
    row(
      'A linked path in a code span, reaching out: backticks',
      'Open `lib/src/a.dart` now.',
      '[[Open \u{FFFC}]]\u{FFFC}\u{FFFC} now.',
      'Open `lib/src/a.dart`',
      config: _files,
    ),
    // Images.
    row(
      'An image selected alone',
      'Before ![a leaf](https://example.com/leaf.png "Leaf") after',
      'Before \n[[\u{FFFC}]]\n after',
      '![a leaf](https://example.com/leaf.png "Leaf")',
    ),
    row(
      'An image crossed',
      'Before ![a leaf](https://example.com/leaf.png) after',
      '[[Before \n\u{FFFC}\n after]]',
      'Before ![a leaf](https://example.com/leaf.png) after',
    ),
    row(
      'An HTML image',
      'See <img src="https://example.com/moss.png" alt="moss"> here',
      '[[See \n\u{FFFC}\n here]]',
      'See ![moss](https://example.com/moss.png) here',
    ),
    // Breaks.
    row(
      'A hard break crossed',
      'First line\\\nsecond line',
      'First [[line\nsecond]] line',
      'line\\\nsecond',
    ),
    row(
      'A soft break as written',
      'First line\nsecond line',
      'First [[line second]] line',
      'line\nsecond',
    ),
    row(
      'Line breaks as typed: each a hard break',
      'First line\nsecond line',
      'First [[line\nsecond]] line',
      'line\\\nsecond',
      config: const MarkdownConfig(lineBreaks: true),
    ),
    row(
      'Line breaks as typed, before a code span',
      'Run this first.\n`make it` next',
      'this [[first.\nmake it next]]',
      'first.\\\n`make it` next',
      config: const MarkdownConfig(lineBreaks: true),
    ),
    // Footnote references.
    row(
      'A footnote reference: its label',
      'Ferns like shade.[^shade]\n\n[^shade]: Mostly.\n',
      '[[Ferns like shade.1]]',
      'Ferns like shade.[^shade]',
      roundTrip: false,
    ),
    // A heading's first word.
    row(
      'The first word of a heading',
      '## Install the pump',
      '[[Install]] the',
      'Install',
    ),
    // Escaping.
    row(
      'HTML-looking text shown as text',
      'Wrap it in &lt;details&gt; tags.',
      '[[Wrap it in <details> tags.]]',
      r'Wrap it in \<details> tags.',
    ),
    row(
      'An entity-looking text',
      'Write &amp;copy; for the sign.',
      '[[Write &copy; for the sign.]]',
      'Write &amp;copy; for the sign.',
    ),
    row(
      'Stars that pair with nothing stay',
      r'delete \*.log and \*.tmp',
      '[[delete *.log and *.tmp]]',
      'delete *.log and *.tmp',
    ),
    row(
      'Underscores inside a word stay',
      'call snake_case_name now',
      '[[call snake_case_name now]]',
      'call snake_case_name now',
    ),
    row(
      'Stars that would pair are escaped',
      r'not \*really\* bold',
      '[[not *really* bold]]',
      r'not \*really\* bold',
    ),
    row(
      'Backticks that would pair are escaped',
      r'a \`tick\` mark',
      '[[a `tick` mark]]',
      r'a \`tick\` mark',
    ),
    row(
      'A bracketed text that would link is escaped',
      r'see \[notes\](plan) here',
      '[[see [notes](plan) here]]',
      r'see \[notes\](plan) here',
    ),
    row('A plus at the start of a line', r'\+ b', '[[+ b]]', r'\+ b'),
    row('A number and a parenthesis', r'1\) x', '[[1) x]]', r'1\) x'),
    row(
      'A hash at the start',
      r'\# not a title',
      '[[# not a title]]',
      r'\# not a title',
    ),
    row(
      'A dash after a soft break',
      'one\n\\- two',
      '[[one - two]]',
      'one\n\\- two',
    ),
    // Streaming.
    row(
      'A live tail: the caret and fresh runs leave no marks',
      'Just now \u{E002}5said\u{E003}\u{E001}',
      '[[Just now said\u{FFFC}]]',
      'Just now said',
      config: const MarkdownConfig(streaming: true),
    ),
  ]);
}
