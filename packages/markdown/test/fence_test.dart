import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/markdown_view.dart';

// A fence safe around a text it didn't write: Nushi's own, around a quoted
// file's lines or an agent's JSON.

void main() {
  test('three backticks around text with none at a line start', () {
    expect(fenceFor(''), '```');
    expect(fenceFor('flour and `salt`'), '```');
    expect(fenceFor('a run mid-line ```` stays'), '```');
  });

  test('one longer than the longest run starting a line', () {
    expect(fenceFor('```go\nbake()\n```'), '````');
    expect(fenceFor('rolls\n  `````\n'), '``````');
    expect(fenceFor('\t````\n```'), '`````');
  });

  test('in tildes, counting tildes only', () {
    expect(fenceFor('```go\nx\n```', char: '~'), '~~~');
    expect(fenceFor('~~~~\ncrumbs\n~~~~', char: '~'), '~~~~~');
  });
}
