import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/settings.dart' show newCodeEditor;
import 'package:nushi/sumi_view.dart';
import 'package:nushi/syntax.dart';
import 'package:nushi/syntax_spans.dart';
import 'package:nushi/theme/theme.dart';
import 'package:sumi/core.dart';
import 'package:sumi/sumi.dart' show CodePlace;

import 'file_edit_helpers.dart';
import 'fill_pixels.dart';
import 'harness.dart';
import 'shown_source.dart';

/// Invented sample files, by extension: multi-line comments and strings,
/// so a line's colour depends on lines above it, and Go's parameters.
/// Whether two ARGB colours are two steps apart at most per channel.
bool _near(int a, int b) {
  for (var shift = 0; shift < 32; shift += 8) {
    if (((a >> shift & 0xFF) - (b >> shift & 0xFF)).abs() > 2) return false;
  }
  return true;
}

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

  // C.2 row 1.2c: a block comment opened far above the lines in view is
  // coloured as a comment there once the view's highlighting settles, as
  // today's whole-text pass colours it.
  testWidgets('a comment over the edge of the lines in view is coloured as '
      'today', (tester) async {
    viewport(tester, const Size(560, 240));
    final text = [
      '/* opens here',
      for (var i = 0; i < 3000; i++) 'inside the comment, value $i',
      '*/',
      'func after() {}',
    ].join('\n');
    const tokens = Tokens.dark;
    await tester.pumpWidget(
      themed(
        banner: false,
        Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: const ValueKey('box'),
            child: SizedBox(
              width: 520,
              height: 200,
              child: CodeTextView(text, path: 'far.go'),
            ),
          ),
        ),
      ),
    );
    shownController(tester).restore(const CodePlace(topLine: 2000));
    await tester.pump();
    await settleSpans(tester);
    final comment = tokens.ink(Capture.comment).color.toARGB32();
    final plain = tokens.text.toARGB32();
    expect(comment, isNot(plain));
    final (pixels, width) = await boxPixels(tester);
    const left = 4 * 80; // clear of the gutter, at four times the size
    var (inComment, inPlain) = (0, 0);
    for (var i = 0; i < pixels.lengthInBytes ~/ 4; i++) {
      if (i % width < left) continue;
      final p = pixelAt(pixels, i);
      if (_near(p, comment)) inComment++;
      if (_near(p, plain)) inPlain++;
    }
    expect(inComment, greaterThan(500));
    expect(inPlain, 0);
  }, variant: onMac);

  // C.2 row 2.2b: today's editor leaves a file over 200,000 characters
  // plain; the new one colours the lines in view, its end after ⌘↓.
  testWidgets('a 1 MiB file is coloured at its end after ⌘↓', (tester) async {
    final text = [
      'package big',
      for (var i = 0; i < 26000; i++) 'var value$i = $i // a plain line',
      '/* a closing note',
      for (var i = 0; i < 40; i++) '   inside the note, line $i',
      '*/',
    ].join('\n');
    expect(utf8.encode(text).length, inExclusiveRange(200000, 1 << 20));
    newCodeEditor.value = true;
    final (d, _) = await openEditor(
      tester,
      {'big.go': utf8.encode(text)},
      open: const ['big.go'],
      brightness: Brightness.dark,
    );
    final e = editOf(d, 'big.go');
    await tapEditor(tester);
    await press(tester, LogicalKeyboardKey.arrowDown, cmd: true);
    await highlightedIn(tester, e);
    await tester.pump();
    final c = sumiController(tester);
    expect(c.selection.primary.head, c.document.length);
    final comment = Tokens.dark.ink(Capture.comment).color.toARGB32();
    final (pixels, width) = await _editorPixels(tester);
    var inComment = 0;
    for (var i = 0; i < pixels.lengthInBytes ~/ 4; i++) {
      if (_near(pixelAt(pixels, i), comment)) inComment++;
    }
    expect(inComment, greaterThan(500), reason: '$width wide');
    await endEditor(tester, d);
  }, variant: onMac);
}

/// What the editable code view shows, at twice its size: the nearest
/// repaint boundary above its text.
Future<(ByteData, int)> _editorPixels(WidgetTester tester) async {
  var at = tester.renderObject(editableCode);
  while (at is! RenderRepaintBoundary) {
    at = at.parent!;
  }
  final boundary = at;
  return (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      return ((await image.toByteData())!, image.width);
    } finally {
      image.dispose();
    }
  }))!;
}
