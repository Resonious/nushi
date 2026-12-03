import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/syntax.dart';
import 'package:nushi/syntax_spans.dart';
import 'package:sumi/core.dart';

/// Invented sample files, by extension: multi-line comments and strings,
/// so a line's colour depends on lines above it, and Go's parameters.
const Map<String, String> _samples = {
  'go': '''
package sample

/* A block comment
   over two lines */
func Scale(width int, label string) (int, error) {
	note := `raw
string`
	return width * 2, nil // trailing
}
''',
  'dart': '''
/// A doc comment.
class Meter {
  const Meter(this.count);
  final int count;
  String get label => \'\'\'
three quotes
\$count\'\'\';
}
''',
  'py': '''
def total(items, start=0):
    """A docstring
    over lines."""
    return sum(items, start)  # comment
''',
  'js': r'''
/* opens here
   and ends here */
const greet = (name) => `hello
${name}`;
export default greet;
''',
  'json': '{\n  "name": "sample",\n  "count": 3,\n  "on": true\n}\n',
  'yaml': 'name: sample\nlist:\n  - one # note\n  - "two"\nblock: |\n  text\n',
  'css': '.card {\n  /* soft */\n  color: #333;\n  margin: 0 4px;\n}\n',
  'html': '<!-- a\ncomment -->\n<div class="row">\n  <p>Text</p>\n</div>\n',
  'rs': 'fn area(w: u32, h: u32) -> u32 {\n    /* nested\n */ w * h\n}\n',
  'sh': '#!/bin/sh\nname="world"\necho "hello \$name" # greet\n',
  'sql': 'SELECT id, name\nFROM items /* all\nof them */\nWHERE id > 3;\n',
  'md': '# Title\n\nSome *text* and `code`.\n\n```go\nfunc a() {}\n```\n',
};

/// The spans the code view's engine gives [raw]'s lines, read through a
/// `CodeDocument` as the package's whole pass hands them over.
List<LineSpans?> _viaEngine(String language, String raw) {
  final doc = CodeDocument.fromRaw(raw);
  return nushiSyntax(
    language,
  ).highlightLines([for (var l = 0; l < doc.lineCount; l++) doc.lineText(l)]);
}

/// Today's spans: the source view's call, on LF text.
Future<List<Uint32List?>> _today(String language, String text) async {
  final [_, lines] = await highlightSides(language, '', text);
  return lines!;
}

List<List<int>?> _plain(List<Uint32List?> spans) => [
  for (final s in spans) s?.toList(),
];

void main() {
  // Decision 7: no colour differs from today's for a file under 200,000
  // units; the whole pass gives the engine every line, long ones whole.
  for (final MapEntry(key: ext, value: text) in _samples.entries) {
    test('the same spans as today: $ext', () async {
      final language = sourceLanguage('sample.$ext', text)!;
      final today = await _today(language, text);
      expect(today.any((s) => s != null), isTrue, reason: 'it highlights');
      expect(_plain(_viaEngine(language, text)), _plain(today));
    });
  }

  test('the same spans with CRLF endings', () async {
    final text = _samples['go']!;
    final today = await _today('go', text);
    final crlf = text.replaceAll('\n', '\r\n');
    expect(_plain(_viaEngine('go', crlf)), _plain(today));
  });

  test('a minified line whole, as today', () async {
    final b = StringBuffer('/* head */ ');
    for (var i = 0; b.length < 20000; i++) {
      b.write('var v$i="s$i";function f$i(a){return a+$i}');
    }
    final text = '$b\n// tail\n';
    final today = await _today('js', text);
    expect(_plain(_viaEngine('js', text)), _plain(today));
  });

  test("Go's parameters keep their capture", () {
    final spans = _viaEngine('go', 'func f(width int) {}\n')[0]!;
    final params = [
      for (var i = 0; i < spans.length; i += 3)
        if (syntaxCaptures[spans[i + 2]] == 'parameter')
          'func f(width int) {}'.substring(spans[i], spans[i] + spans[i + 1]),
    ];
    expect(params, isNotEmpty);
  });

  test('whole passes up to 200,000 units, no line state', () {
    final engine = nushiSyntax('go');
    expect(engine.wholePassLimit, 200000);
    expect(engine.lineTokenizer, isNull);
    expect(nushiSyntax('no-such-language').highlightLines(['a', 'b']), [
      null,
      null,
    ]);
  });
}
