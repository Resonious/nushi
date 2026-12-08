import 'package:markdown_view/markdown_view.dart';

import 'copy_table.dart';

// The table test, part 2: blocks, lists, quotes, rules and footnotes.

const _item = '- Run **the linter** with `FAST=1` set, then `make test`.';

const _steps = '- Dig the bed\n- Add compost\n- Plant seeds\n';

const _numbered = '1. Sow\n2. Water\n3. Thin out\n4. Harvest\n';

const _nested = '''
- Prepare
  - Clear weeds
    - Pull roots
  - Rake soil
- Plant
''';

const _nestedNumbers = '''
1. Alpha step
2. Beta step
   1. Beta one
   2. Beta two
   3. Beta three
3. Gamma step
''';

const _footnoteApart =
    'Ferns like shade.[^shade]\n\nMore words after.\n\n'
    '[^shade]: Mostly in spring.\n';

void main() {
  testRows([
    // The reported case, its bullet taken too.
    row(
      'A bullet included: the same line',
      _item,
      '[[• Run the linter with FAST=1 set, then make test.]]',
      _item,
    ),
    // Paragraphs.
    row(
      'Paragraphs: a blank line between',
      'Rain came early.\n\nThe beds held.',
      'came [[early.\nThe]] beds',
      'early.\n\nThe',
    ),
    // Headings.
    row(
      'A heading reaching out: ATX at its level',
      'Setup\n-----\n\nDig first.',
      '[[Setup\nDig]] first.',
      '## Setup\n\nDig',
    ),
    row(
      "A heading's mark taken",
      '## Install',
      '[[\u{FFFC}Install]]',
      '## Install',
      config: const MarkdownConfig(headingMarks: true),
    ),
    row(
      'Inside a heading: no marker',
      '## Install',
      '\u{FFFC}[[Install]]',
      'Install',
      config: const MarkdownConfig(headingMarks: true),
    ),
    // Bullet items.
    row(
      'Crossing items: a marker on each, the first too',
      _steps,
      'Dig the [[bed\n• Add]] compost',
      '- bed\n- Add',
    ),
    row('One bullet alone', _steps, '[[• Add compost]]', '- Add compost'),
    row('Inside one item: no marker', _steps, 'Add [[compost]]', 'compost'),
    row(
      'An item reaching out to the next block',
      '- Dig the bed\n\nThen rest.',
      'the [[bed\nThen]] rest',
      '- bed\n\nThen',
    ),
    // Numbered items.
    row(
      'Numbered: from item 3 its own number',
      _numbered,
      '[[3. Thin out\n4. Harvest]]',
      '3. Thin out\n4. Harvest',
    ),
    row(
      'Numbered: crossing without the number',
      _numbered,
      'Thin [[out\n4. Harv]]est',
      '3. out\n4. Harv',
    ),
    row(
      'Numbered from a start',
      '7. Seven\n8. Eight\n',
      '[[7. Seven\n8.]] Eight',
      '7. Seven\n8.',
    ),
    // Task items.
    row(
      'Tasks keep their boxes',
      '- [ ] Order seeds\n- [x] Sharpen hoe\n',
      '[[☐ Order seeds\n☑ Sharpen hoe]]',
      '- [ ] Order seeds\n- [x] Sharpen hoe',
    ),
    // Nested lists.
    row(
      'Nested: relative to the first touched item',
      _nested,
      'Clear [[weeds\n• Pull roots]]',
      '- weeds\n  - Pull roots',
    ),
    row(
      'Nested: starting deeper than it ends, clamped to column 0',
      _nested,
      'Pull [[roots\n• Rake soil\n• Plant]]',
      '- roots\n- Rake soil\n- Plant',
    ),
    row(
      'Nested numbers: the clamped parent takes the other delimiter',
      _nestedNumbers,
      '[[Beta two\n3. Beta three\n3. Gamma]] step',
      '2. Beta two\n3. Beta three\n3) Gamma',
    ),
    row(
      'Nested numbers: from the last nested item',
      _nestedNumbers,
      'Beta [[three\n3. Gamma]] step',
      '3. three\n3) Gamma',
    ),
    row(
      'Nested numbers three deep: each clamped level its own delimiter',
      '1. Top\n   1. Mid\n      1. Low one\n      2. Low two\n'
          '   2. Mid two\n2. Top two\n',
      'Low [[two\n2. Mid two\n2. Top]] two',
      '2. two\n2) Mid two\n2. Top',
    ),
    row(
      'Nested: from the top down',
      _nested,
      '[[• Prepare\n• Clear weeds\n• Pull]] roots',
      '- Prepare\n  - Clear weeds\n    - Pull',
    ),
    row(
      'Nested under a number: indented to its content',
      '1. Sow\n   - beans\n2. Water\n',
      '[[1. Sow\n• beans]]',
      '1. Sow\n   - beans',
    ),
    row(
      'A loose list keeps its blank lines',
      '- Dig\n\n- Rake\n',
      '[[• Dig\n• Rake]]',
      '- Dig\n\n- Rake',
    ),
    // Quotes.
    row(
      'A quote reaching out',
      '> Water at dawn.\n\nThen weed.',
      'at [[dawn.\nThen]] weed',
      '> dawn.\n\nThen',
    ),
    row(
      'Inside a quote: no marker',
      '> Water at dawn.\n>\n> Not at noon.',
      'at [[dawn.\nNot]] at',
      'dawn.\n\nNot',
    ),
    row(
      'A nested quote',
      '> Outer words\n>\n> > Inner words\n\nAfter.',
      '[[Outer words\nInner words\nAfter.]]',
      '> Outer words\n>\n> > Inner words\n\nAfter.',
    ),
    row(
      'A list in a quote',
      '> - one\n> - two\n',
      '[[• one\n• two]]',
      '- one\n- two',
    ),
    // Rules.
    row(
      'A rule crossed',
      'Above.\n\n---\n\nBelow.',
      '[[Above.\n---\nBelow.]]',
      'Above.\n\n---\n\nBelow.',
    ),
    // HTML shown as text.
    row(
      'HTML shown as text: its lines, escaped',
      '<details>\n<summary>More</summary>\n</details>\n',
      '[[<details>\n<summary>More</summary>\n</details>]]',
      '\\<details>\\\n\\<summary>More\\</summary>\\\n\\</details>',
    ),
    // Footnotes.
    row(
      'A footnote definition reaching out, its backlink left out',
      'Ferns like shade.[^shade]\n\n[^shade]: Mostly in spring.\n',
      '[[Ferns like shade.1\n1. Mostly in spring.]]',
      'Ferns like shade.[^shade]\n\n[^shade]: Mostly in spring.',
      roundTrip: false,
    ),
    row(
      'A footnote definition without its reference: as it showed, numbered',
      _footnoteApart,
      'More [[words after.\n1. Mostly]] in spring',
      'words after.\n\n1. Mostly',
    ),
    row(
      'A footnote definition alone, its number taken',
      _footnoteApart,
      '[[1. Mostly in spring.]]',
      '1. Mostly in spring.',
    ),
    row(
      'Inside a footnote definition',
      'Ferns like shade.[^shade]\n\n[^shade]: Mostly in spring.\n',
      'Mostly [[in spring]].',
      'in spring',
    ),
    // Line starts that would open a block.
    row(
      'A list marker in text is escaped',
      r'\- not an item',
      '[[- not an item]]',
      r'\- not an item',
    ),
    row(
      'Two lists of a kind kept apart by their markers',
      '- one\n\n* two\n',
      '[[• one\n• two]]',
      '- one\n\n* two',
    ),
    row(
      'Two numbered lists kept apart',
      '1. one\n\n1) two\n',
      '[[1. one\n1. two]]',
      '1. one\n\n1) two',
    ),
  ]);
}
