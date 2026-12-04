import 'package:sumi/core.dart';
import 'package:sumi/src/fold/scan.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

/// The ranges the scanner finds in [lines] for language [id], as
/// `header→lastHidden kind`.
List<String> _scan(String? id, List<String> lines) {
  final doc = CodeDocument.fromLines(lines);
  final scan = FoldScan(doc, LanguageProfile.forLanguage(id), tabSize: 4).run();
  return [
    for (var i = 0; i < scan.headers.length; i++)
      _range(scan.headers[i], scan.lastHidden[i], scan.kinds[i]),
  ];
}

String _range(int header, int lastHidden, int kind) =>
    '$header→$lastHidden ${FoldKind.values[kind].name}';

const _go = [
  'package a', 'import (', '"fmt"', '"os"', ')', 'func f() {', //
  'if x {', 'a()', '} else {', 'b()', '}', '}',
];

void main() {
  setUp(CoreStats.reset);

  // FS1: one test per row of A.8.3.5.
  test('Go', () {
    expect(_scan('go', _go), [
      '1→3 bracket', '5→10 bracket', '6→7 bracket', '8→9 bracket', //
    ]);
  });

  test('Go with a brace in a string', () {
    final lines = [..._go]..insert(6, 's := "}"');
    expect(_scan('go', lines), [
      '1→3 bracket', '5→11 bracket', '7→8 bracket', '9→10 bracket', //
    ]);
  });

  test('Python', () {
    expect(
      _scan('python', [
        'import os', 'import sys', '', 'class A:', '    def f(self):', //
        '        return 1', '', '    def g(self, x,', '          y):',
        '        if x:', '            pass',
      ]),
      ['3→10 indent', '4→5 indent', '7→10 indent', '9→10 indent'],
    );
  });

  test('YAML', () {
    expect(
      _scan('yaml', [
        'root:', '  list:', '  - a: 1', '    b: 2', '  map: {x: 1}', //
      ]),
      ['0→4 indent', '1→3 indent', '2→3 indent'],
    );
  });

  test('JSON', () {
    expect(
      _scan('json', [
        '{', '  "a": [', '    1,', '    2', '  ],', '  "e": {}', '}', //
      ]),
      ['0→5 bracket', '1→3 bracket'],
    );
  });

  test('Markdown', () {
    expect(
      _scan('markdown', [
        '# Title', 'text', '## Part', '```go', '# not', '```', '', //
        '## Next', 'end',
      ]),
      ['0→8 heading', '2→5 heading', '3→4 block', '7→8 heading'],
    );
  });

  test('Ruby', () {
    expect(_scan('ruby', ['class Foo', '  def bar', '    1', '  end', 'end']), [
      '0→3 indent',
      '1→2 indent',
    ]);
  });

  test('Dart', () {
    expect(
      _scan('dart', [
        '/* outer', '/* nested */', '{ */', 'class A {', '  int x;', '}', //
      ]),
      ['0→1 block', '3→4 bracket'],
    );
  });

  test('a call over two lines', () {
    expect(_scan('go', ['foo(a,', ' b)']), isEmpty);
  });

  test('one 2 MB line', () {
    expect(_scan('javascript', [oneLine(2000000)]), isEmpty);
  });

  // A line over longLineUnits is never joined: its indent comes from its
  // leading whitespace and its tokens are skipped, so brackets around it
  // fold as if it held none, and a comment open across it stays open.
  test('a long line is read for its indent only', () {
    final long = '\t\t${oneLine(5000)}{(';
    expect(_scan('go', ['func f() {', long, '}']), ['0→1 bracket']);
    expect(_scan('go', ['/*', long, '*/', 'x']), ['0→1 block']);
    expect(_scan('python', ['def f():', long, '  y', 'z']), ['0→2 indent']);
    final blank = ' ' * 5000;
    expect(_scan('python', ['def f():', '  x', blank, '  y']), ['0→3 indent']);
    expect(CoreStats.unitsJoined, 0);
  });

  // FS2: research-folding 4.6's shapes; a bracket inside a string,
  // comment or block scalar makes no bracket range.
  test('brackets in strings and comments are skipped', () {
    List<String> brackets(String id, List<String> lines) =>
        _scan(id, lines).where((r) => r.endsWith('bracket')).toList();

    expect(brackets('go', ['x := `{', '[', '`', 'y := 1']), isEmpty);
    expect(brackets('rust', ['/* a /* {', '*/ [ */', "let c = '{';"]), isEmpty);
    expect(brackets('rust', ['let s = r#"{', '[', '"#;']), isEmpty);
    expect(brackets('yaml', ['a: 1 # {', 'b: 2', '# [', 'c: 3']), isEmpty);
    expect(brackets('yaml', ['text: |', '  {', '  [', 'next: 1']), isEmpty);
    expect(_scan('python', ['s = """', '{', '[', '"""', 'x = 1']), [
      '0→2 block',
    ]);
    expect(_scan('dart', ["r'{'", 'x;', "'''", '(', "'''", 'y;']), [
      '2→3 block',
    ]);
  });

  // FS5.
  test('sliced scan equals one pass', () {
    final doc = CodeDocument.fromRaw(codeLines(3000));
    final whole = FoldScan(
      doc,
      LanguageProfile.forLanguage('go'),
      tabSize: 4,
    ).run();
    for (final budget in [1, 7, 100, 4096]) {
      final sliced = FoldScan(
        doc,
        LanguageProfile.forLanguage('go'),
        tabSize: 4,
      );
      var steps = 0;
      while (!sliced.done) {
        sliced.step(budget);
        steps++;
        expect(steps, lessThan(10000000), reason: 'the scan ends');
      }
      expect(sliced.headers, whole.headers);
      expect(sliced.lastHidden, whole.lastHidden);
      expect(sliced.kinds, whole.kinds);
      expect(sliced.indentColumns, whole.indentColumns);
    }
  });
}
