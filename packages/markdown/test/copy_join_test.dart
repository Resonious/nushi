import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/markdown_view.dart';
import 'package:markdown_view/src/copy/slot_text.dart';

// Blocks a selection copied as Markdown, put together: a blank line
// between two, and only what keeps two blocks two.

void main() {
  test('one block is left as it is, spaces and all', () {
    expect(joinMarkdown(['', 'make test ', '  ']), 'make test ');
  });

  test('blocks get a blank line between them, their own edges trimmed', () {
    expect(
      joinMarkdown(['First words.\n\n', '\n\nSecond words.', 'Third.']),
      'First words.\n\nSecond words.\n\nThird.',
    );
  });

  test('a block ending in an open fence is closed with its fence', () {
    expect(
      joinMarkdown(['Run it:\n\n````sh\nmake all', 'After.']),
      'Run it:\n\n````sh\nmake all\n````\n\nAfter.',
    );
    expect(
      joinMarkdown(['```\nshut\n```', 'After.']),
      '```\nshut\n```\n\nAfter.',
    );
  });

  test('a list after a list of the same marker takes the other one, its '
      'nested items and code left alone', () {
    expect(
      joinMarkdown([
        '- one\n- two',
        [
          '- three',
          '  - deep',
          '  ```',
          '- not an item',
          '  ```',
          '- four',
          '',
          'Words.',
          '',
          '- later list',
        ].join('\n'),
      ]),
      '- one\n- two\n\n* three\n  - deep\n  ```\n- not an item\n  ```\n'
      '* four\n\nWords.\n\n- later list',
    );
    expect(
      joinMarkdown(['1. one\n\n   more of one', '3. three']),
      '1. one\n\n   more of one\n\n3) three',
    );
    expect(
      joinMarkdown(['* one', '* two']),
      '* one\n\n- two',
      reason: 'a star list after a star list takes a dash',
    );
    expect(joinMarkdown(['- one', '1. two']), '- one\n\n1. two');
    expect(
      joinMarkdown(['- one\n\nWords.', '- two']),
      '- one\n\nWords.\n\n- two',
    );
  });

  test('text copied as shown is escaped as little as shows it again', () {
    expect(
      markdownOfShown('Edit app/__init__.py'),
      r'Edit app/\_\_init\_\_.py',
    );
    expect(markdownOfShown('delete *.log and *.tmp'), 'delete *.log and *.tmp');
    expect(
      markdownOfShown('# not a heading\n• a bullet'),
      '\\# not a heading\\\n• a bullet',
    );
  });

  test('lines copied as shown stay lines: a hard break between two, a '
      'blank line kept as a gap', () {
    const shown =
        'Thought\nFirst I look at *this* file.\nThen I fix the clock.\n'
        '- not a list\n\nNext part.';
    final written = markdownOfShown(shown);
    expect(
      written,
      'Thought\\\nFirst I look at \\*this\\* file.\\\n'
      'Then I fix the clock.\\\n\\- not a list\n\nNext part.',
    );
    expect(
      SlotText.of(written, const MarkdownConfig()).text.trim(),
      'Thought\nFirst I look at *this* file.\nThen I fix the clock.\n'
      '- not a list\nNext part.',
    );
  });
}
