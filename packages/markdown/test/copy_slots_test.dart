import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:markdown_view/markdown_view.dart';
import 'package:markdown_view/src/copy/slots.dart';

/// What each slot of [data] shows, an atom as `[tag]`.
List<String> _shown(
  String data, [
  MarkdownConfig config = const MarkdownConfig(),
]) => [
  for (final s in slotsOf(data, config))
    if (s is AtomSlot)
      '[${s.element.tag}]'
    else if (s is RuleSlot)
      '[hr]'
    else
      s.shown,
];

void main() {
  test("a list item's bullet is its own slot, then its text with each "
      'character from its node', () {
    const source = '- Run **the linter** with `FAST=1` set, then `make test`.';
    final slots = slotsOf(source, const MarkdownConfig());
    expect(slots.map((s) => s.shown), [
      '•',
      'Run the linter with FAST=1 set, then make test.',
    ]);
    final bullet = slots.first as BulletSlot;
    expect(bullet.item.tag, 'li');
    final run = slots.last as RunSlot;
    expect(run.block?.tag, 'li');
    final nodes = [
      for (final s in run.segments.cast<TextSegment>())
        (s.shown, (s.node as md.Text).text),
    ];
    expect(nodes, [
      ('Run ', 'Run '),
      ('the linter', 'the linter'),
      (' with ', ' with '),
      ('FAST=1', 'FAST=1'),
      (' set, then ', ' set, then '),
      ('make test', 'make test'),
      ('.', '.'),
    ]);
  });

  test('numbers count from where the list starts; a task has its box', () {
    expect(_shown('3. third\n4. fourth\n'), ['3.', 'third', '4.', 'fourth']);
    expect(_shown('- [ ] to do\n- [x] done\n'), ['☐', 'to do', '☑', 'done']);
    expect(_shown('- outer\n  1. inner\n'), ['•', 'outer', '1.', 'inner']);
  });

  test('a soft break shows as a space from its newline, or as typed', () {
    final run = slotsOf('one\ntwo', const MarkdownConfig()).single as RunSlot;
    expect(run.shown, 'one two');
    final seg = run.segments.single as TextSegment;
    expect(seg.from, [0, 1, 2, 3, 4, 5, 6]);
    expect(seg.from[3], 'one\ntwo'.indexOf('\n'));
    expect(
      slotsOf('one\ntwo', const MarkdownConfig(lineBreaks: true)).single.shown,
      'one\ntwo',
    );
  });

  test('a hard break is a newline, the next line without its spaces', () {
    final run = slotsOf('one  \n   two', const MarkdownConfig()).single;
    expect(run.shown, 'one\ntwo');
  });

  test('blocks follow one another; a code block and a rule are not runs', () {
    expect(_shown('# Title\n\nWords.\n\n---\n\n```\ncode\n```\n\n> Quoted\n'), [
      'Title',
      'Words.',
      '[hr]',
      '[pre]',
      'Quoted',
    ]);
  });

  test("a table's cells, row by row, an empty one as empty text", () {
    expect(_shown('| A | B |\n|:-|-:|\n| 1 |  |\n'), ['A', 'B', '1', '']);
  });

  test('an image splits its line; one whose address fails, too', () {
    expect(_shown('Before ![leaf](https://example.com/leaf.png) after'), [
      'Before ',
      '[img]',
      ' after',
    ]);
    expect(_shown('See <img src="https://example.com/a.png" alt="a"> it'), [
      'See ',
      '[htmlimg]',
      ' it',
    ]);
  });

  test('a linked file is a widget for each piece of its path, in code or '
      'plain text; one not linked stays text', () {
    const config = MarkdownConfig(files: {'lib/src/a.dart', 'notes.md'});
    final slots = slotsOf(
      'Open `lib/src/a.dart`, notes.md and `other.md`.',
      config,
    );
    final run = slots.single as RunSlot;
    expect(run.shown, 'Open \u{FFFC}\u{FFFC}\u{FFFC}, \u{FFFC} and other.md.');
    final atoms = run.segments.whereType<AtomSegment>().toList();
    expect(atoms.map((a) => (a.element.tag, a.count)), [
      ('code', 3),
      ('filepath', 1),
    ]);
  });

  test('with chips, a link is one segment of its whole text; a heading '
      'starts with its mark', () {
    const config = MarkdownConfig(chips: true, headingMarks: true);
    final slots = slotsOf(
      '## Plan\n\nSee [the **board**](https://example.com/b).',
      config,
    );
    expect(slots.map((s) => s.shown), ['\u{FFFC}Plan', 'See the board.']);
    final chip = (slots.last as RunSlot).segments[1] as ChipSegment;
    expect(chip.element.attributes['href'], 'https://example.com/b');
  });

  test('a link with no text draws nothing; without chips its text is '
      'its children', () {
    expect(_shown('a [](https://example.com) b'), ['a  b']);
    expect(_shown('a [*x*](https://example.com) b'), ['a x b']);
  });

  test("a footnote's reference shows its number; its definition is a "
      'numbered list at the end', () {
    final shown = _shown('Fact.[^n]\n\n[^n]: The source.\n');
    expect(shown.first, 'Fact.1');
    expect(shown.sublist(1, 2), ['1.']);
    expect(shown.last, startsWith('The source.'));
  });

  test('while streaming, the caret is a widget and a fresh run its text', () {
    const config = MarkdownConfig(streaming: true);
    final slots = slotsOf('Just now \u{E002}5said\u{E003}\u{E001}', config);
    final run = slots.single as RunSlot;
    expect(run.shown, 'Just now said\u{FFFC}');
    expect(run.segments.last, isA<AtomSegment>());
  });

  test('an atom drawn is the one parsed when its tag, attributes and text '
      'are; an image by what its builder gets', () {
    final parsed =
        (slotsOf(
                  '![moss](https://example.com/m.png#20x20 "Moss")',
                  const MarkdownConfig(),
                ).single
                as AtomSlot)
            .element;
    expect(
      sameAtom(
        imageAtom(Uri.parse('https://example.com/m.png'), 'Moss', 'moss'),
        parsed,
      ),
      isTrue,
    );
    expect(
      sameAtom(
        imageAtom(Uri.parse('https://example.com/m.png'), null, 'moss'),
        parsed,
      ),
      isFalse,
    );
  });
}
