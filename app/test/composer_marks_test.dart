import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/composer_marks.dart';

// The composer's Markdown reader (markRuns): which constructs a text holds,
// where, and how long their markers are, in UTF-16 units.

/// [text]'s constructs as `kind open|inner|close`, in order.
List<String> _marks(String text) => [
  for (final m in markRuns(text)) _shown(text, m),
];

String _shown(String text, MarkSpan m) {
  final open = text.substring(m.start, m.start + m.open);
  final inner = text.substring(m.start + m.open, m.end - m.close);
  final close = text.substring(m.end - m.close, m.end);
  return '${m.kind.name} $open|$inner|$close';
}

void main() {
  for (final (name, text, want) in <(String, String, List<String>)>[
    ('plain text', 'just words here', []),
    ('bold', 'a **big** deal', ['bold **|big|**']),
    ('bold, underscores', 'a __big__ deal', ['bold __|big|__']),
    ('italic', 'an *odd* one', ['italic *|odd|*']),
    ('italic, underscores', 'an _odd_ one', ['italic _|odd|_']),
    ('bold italic', '***loud***', ['boldItalic ***|loud|***']),
    ('strike', 'was ~~old~~ new', ['strike ~~|old|~~']),
    ('one tilde strikes too', 'about ~5 or ~6~', ['strike ~|6|~']),
    ('one tilde each side', '~one~ tilde', ['strike ~|one|~']),
    ('tildes in a word', 'x~~y~~z', ['strike ~~|y|~~']),
    ('spaced tildes are text', '~ a ~', []),
    ('inline code', 'run `make` now', ['code `|make|`']),
    ('double backticks hold markers', '``**x**`` y', ['code ``|**x**|``']),
    (
      'a backtick in double ones, a space each side',
      'a `` `b` `` c',
      ['code `` |`b`| ``'],
    ),
    ('a lone backtick in double ones', '``a ` b``', ['code ``|a ` b|``']),
    (
      'a run closes only on one as long',
      'x ```a`` b``` y',
      ['code ```|a`` b|```'],
    ),
    (
      'one space is kept, not stripped',
      '`  ` and ` a`',
      ['code `|  |`', 'code `| a|`'],
    ),
    ('an escaped run opens nothing', r'\``x` y', []),
    (
      'a backslash in code is text',
      r'`a\` *b*',
      [r'code `|a\|`', 'italic *|b|*'],
    ),
    (
      'link',
      'see [the guide](https://example.com/a_b_c) first',
      ['link [|the guide|](https://example.com/a_b_c)'],
    ),
    (
      'link text styled, its URL not',
      '[**go** here](/x*y*z)',
      ['link [|**go** here|](/x*y*z)', 'bold **|go|**'],
    ),
    ('a URL holds no emphasis', 'https://example.com/_private_/x', []),
    ('nor stars', 'see https://example.com/a*b*c now', []),
    ('a www URL', 'www.example.com/_x_/y and _z_', ['italic _|z|_']),
    ('an angled URL', '<https://example.com/_x_/y> _z_', ['italic _|z|_']),
    (
      'a URL ends before its last stop',
      'at https://example.com/a_. _b_',
      ['italic _|b|_'],
    ),
    (
      'a URL in emphasis',
      '*https://example.com/x* y',
      ['italic *|https://example.com/x|*'],
    ),
    (
      'a URL in brackets leaves the )',
      '(https://example.com/_a_) _b_',
      ['italic _|b|_'],
    ),
    (
      'a URL after a letter is no URL',
      'xhttps://example.com/_a_',
      ['italic _|a|_'],
    ),
    ('no domain, no URL', 'https://localhost/_a_', ['italic _|a|_']),
    ('a URL holds backticks', 'https://example.com/`x` _y_', ['italic _|y|_']),
    (
      'code holds a URL',
      '`https://a.example/_x_` _y_',
      ['code `|https://a.example/_x_|`', 'italic _|y|_'],
    ),
    ('a URL takes brackets after it', '[see https://example.com/_a_](u)', []),
    ('a space in a URL is no link', '[a](b c) x', []),
    (
      'a URL in angle brackets may hold one',
      '[a](<b c>) x',
      ['link [|a|](<b c>)'],
    ),
    ('a link with a title', '[a](u "the t") x', ['link [|a|](u "the t")']),
    ('an unclosed title is no link', '[a](u "t) x', []),
    (
      'a URL holds balanced parentheses',
      '[a](b(c)) tail',
      ['link [|a|](b(c))'],
    ),
    ('an escaped parenthesis', r'[a](u\)) y', [r'link [|a|](u\))']),
    (
      'a link text holds balanced brackets',
      '[a [b] c](u)',
      ['link [|a [b] c|](u)'],
    ),
    ('an empty URL', '[a]() x', ['link [|a|]()']),
    ('no link in a link', '[a [b](c) d](e)', ['link [|b|](c)']),
    ('an image is not drawn', '![**alt**](u.png) *x*', ['italic *|x|*']),
    (
      'an image in a link',
      '[![i](p) *go*](u)',
      ['link [|![i](p) *go*|](u)', 'italic *|go|*'],
    ),
    ('a space before the ( is no link', '[a] (u) x', []),
    ('heading', '## Plan\nbody', ['heading ## |Plan|']),
    ('heading of six', '###### deep', ['heading ###### |deep|']),
    ('a heading closes with #s', '## Title ##', ['heading ## |Title| ##']),
    ('and spaces after them', '### x ###   ', ['heading ### |x| ###   ']),
    ('a # in a word is text', '# foo#', ['heading # |foo#|']),
    ('an empty heading', '#\nx', ['heading #||']),
    ('only #s', '## ##', ['heading ## ||##']),
    ('a heading in a list item', '- # x', ['list - ||', 'heading # |x|']),
    ('a numbered line after text starts at one', 'we shipped\n2. things', []),
    ('one may follow text', 'we shipped\n1. things', ['list 1. ||']),
    ('a list goes on past one', '1. a\n2. b', ['list 1. ||', 'list 2. ||']),
    ('a rule of spaced stars', '* * *', []),
    ('or dashes', '- - -', []),
    ('or underscores', '_ _ _', []),
    ('seven # is text', '####### deep', []),
    ('# with no space is text', '#tag and #1', []),
    ('quote', '> said so', ['quote > |said so|']),
    ('nested quote', '> > again', ['quote > > |again|']),
    (
      'list markers',
      '- one\n* two\n+ three\n12. four\n3) five',
      ['list - ||', 'list * ||', 'list + ||', 'list 12. ||', 'list 3) ||'],
    ),
    ('indented list marker', '  - inner', ['list - ||']),
    ('a list item in a quote', '> - item', ['quote > |- item|', 'list - ||']),
    (
      'a list item with bold',
      '* **key** point',
      ['list * ||', 'bold **|key|**'],
    ),
    (
      'a heading with italic',
      '# The *real* plan',
      ['heading # |The *real* plan|', 'italic *|real|*'],
    ),
    ('unclosed bold', 'a **big deal', []),
    ('unclosed italic', 'an *odd one', []),
    ('unclosed code', 'run `make', []),
    ('unclosed link', 'see [the guide](https://example.com', []),
    ('bold does not cross lines', 'a **big\ndeal**', []),
    ('mismatched lengths', 'a **big* deal', []),
    (
      'nested bold in italic',
      '*a **b** c*',
      ['italic *|a **b** c|*', 'bold **|b|**'],
    ),
    (
      'nested italic in bold',
      '**a _b_ c**',
      ['bold **|a _b_ c|**', 'italic _|b|_'],
    ),
    ('code in bold', '**run `x`**', ['bold **|run `x`|**', 'code `|x|`']),
    (
      'markers inside code',
      'a `**not** _bold_` b',
      ['code `|**not** _bold_|`'],
    ),
    ('code wins over emphasis it crosses', '*a `b*` c', ['code `|b*|`']),
    ('escaped markers', r'\*not\* and \*\*not\*\* and \`no\`', []),
    ('an escaped closer', r'*a\*', []),
    ('escaped backslash then marker', r'\\*yes*', ['italic *|yes|*']),
    ('underscore inside words', 'snake_case_name and x_y', []),
    ('star inside words', 'un*frigging*believable', ['italic *|frigging|*']),
    ('spaced stars are text', '2 * 3 * 4', []),
    ('a rule is text', '***\n---', []),
    (
      'fenced block',
      'a\n```sh\n**x** `y`\n```\nb',
      ['fence ```sh\n|**x** `y`\n|```'],
    ),
    (
      'a fence left open styles nothing after it',
      'a **b**\n```\n**c** `d`',
      ['bold **|b|**'],
    ),
    ('tilde fence', '~~~\n~~x~~\n~~~', ['fence ~~~\n|~~x~~\n|~~~']),
    (
      'a fence in a list item',
      '- ```sh\n  ls *x* now\n  ```\nnext **bold**',
      ['list - ||', 'fence ```sh\n|  ls *x* now\n  |```', 'bold **|bold|**'],
    ),
    (
      'a fence indented in an ordered item',
      '1. step\n    ```\n    a*b*c\n    ```',
      ['list 1. ||', 'fence ```\n|    a*b*c\n    |```'],
    ),
    (
      'a fence in a quote',
      '> ```\n> **x**\n> ```',
      ['quote > ||', 'fence ```\n|> **x**\n> |```', 'quote > ||', 'quote > ||'],
    ),
    (
      'a fence left open in a quote holds what follows, as the transcript '
          'reads it',
      '> ```\n> **x**\nout *y*',
      ['quote > ||'],
    ),
    ('and one in a list item', '- ```\n  a*b*c\nout *y*', ['list - ||']),
    (
      'a fence four spaces in is code text',
      'a\n\n    ```\n    **x**',
      ['indented |```|', 'indented |**x**|'],
    ),
    (
      'an indented block after a blank line',
      'a\n\n    x = a*b*c\n\n\ty = **z**',
      ['indented |x = a*b*c|', 'indented |y = **z**|'],
    ),
    ('a tab at the start is code', '\t**x**', ['indented |**x**|']),
    (
      'an indented line goes on a paragraph',
      'a\n    **x** too',
      ['bold **|x|**'],
    ),
    (
      'an indented line in a list item is its text',
      '- a\n\n    **x** in it',
      ['list - ||', 'bold **|x|**'],
    ),
    (
      'deeper than the item is code',
      '- a\n\n      **x**',
      ['list - ||', 'indented |**x**|'],
    ),
    ('CJK', '日本語の**太字**です', ['bold **|太字|**']),
    ('CJK punctuation', '「*強調*」と', ['italic *|強調|*']),
    ('emoji', '🎉 **party** 🎉 `ok`', ['bold **|party|**', 'code `|ok|`']),
  ]) {
    test(name, () => expect(_marks(text), want));
  }

  test('offsets are UTF-16 units', () {
    const text = '🎉**x**';
    final m = markRuns(text).single;
    expect((m.start, m.end), (2, 7));
  });

  test('a very long text reads in one pass, each line on its own', () {
    const line = 'a **b** and *c* with `d` and [e](f) and ~~g~~ ';
    final text = List.filled(4000, line).join('\n');
    final marks = markRuns(text);
    expect(marks, hasLength(4000 * 5));
    expect(marks.last.end, text.length - 1);
    // Openers with no closer don't make it quadratic.
    final open = '**a ' * 50000;
    final watch = Stopwatch()..start();
    expect(markRuns(open), isEmpty);
    expect(markRuns('[a](b ' * 50000), isEmpty);
    expect(markRuns('[a](b(' * 50000), isEmpty);
    expect(markRuns('[a](b "' * 50000), isEmpty);
    expect(markRuns('[' * 100000 + ']' * 100000), isEmpty);
    // Runs of backticks each of its own length: none closes.
    final ticks = [for (var n = 1; n <= 600; n++) '`' * n].join('a');
    expect(markRuns(ticks), isEmpty);
    expect(markRuns('_www.a' * 30000), isEmpty);
    expect(markRuns('<ab:x ' * 30000 + '<ab:${'x' * 100000}'), isEmpty);
    expect(watch.elapsedMilliseconds, lessThan(2000));
  });
}
