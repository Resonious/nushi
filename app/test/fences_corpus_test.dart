import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/markdown_view.dart';

// Markdown that reads the same as CommonMark has it is drawn as before:
// the reading of nested fences (ADR 0155) changes nothing in the Markdown
// the repository holds (its docs, its site, its README) nor in any string
// the app's and the Markdown package's tests draw, but the nested samples
// the fences tests are about.

/// The files of the tests about nested fences, whose strings nest on
/// purpose: a selection's copy of same-length nested fences, as drawn,
/// among them.
const _nesting = {
  'fences_samples.dart',
  'fences_test.dart',
  'fences_corpus_test.dart',
  'nested_fences_test.dart',
  'copy_code_tables_test.dart',
};

/// The string literals of Dart [source], adjacent ones joined as Dart
/// joins them, escapes read (an interpolation stays as written).
List<String> _literals(String source) {
  final literal = RegExp(
    r"""r'[^'\n]*'|r"[^"\n]*"|'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*"|//[^\n]*""",
  );
  final out = <String>[];
  StringBuffer? joined;
  var last = -1;
  for (final m in literal.allMatches(source)) {
    final s = m[0]!;
    if (s.startsWith('//')) continue;
    final adjacent =
        joined != null && source.substring(last, m.start).trim().isEmpty;
    if (!adjacent) {
      if (joined != null) out.add(joined.toString());
      joined = StringBuffer();
    }
    joined.write(_unescape(s));
    last = m.end;
  }
  if (joined != null) out.add(joined.toString());
  return out;
}

String _unescape(String s) {
  if (s.startsWith('r')) return s.substring(2, s.length - 1);
  final body = s.substring(1, s.length - 1);
  return body.replaceAllMapped(RegExp(r'\\(.)'), (m) {
    return switch (m[1]!) {
      'n' => '\n',
      't' => '\t',
      'r' => '\r',
      final c => c,
    };
  });
}

Iterable<File> _files(String dir, String ending) =>
    Directory(dir)
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith(ending) && !f.path.contains('/build/'));

void main() {
  test("the repository's Markdown reads as CommonMark has it", () {
    var read = 0;
    for (final f in [
      ..._files('../docs', '.md'),
      ..._files('../site', '.md'),
      File('../README.md'),
      File('../AGENTS.md'),
    ]) {
      final text = f.readAsStringSync();
      expect(widenedFences(text), isEmpty, reason: f.path);
      expect(widenedFences(text, streaming: true), isEmpty, reason: f.path);
      read++;
    }
    expect(read, greaterThan(100));
  });

  test("the tests' strings read as CommonMark has them", () {
    var fenced = 0;
    for (final f in [
      ..._files('test', '.dart'),
      ..._files('../packages/markdown/test', '.dart'),
    ]) {
      if (_nesting.contains(f.uri.pathSegments.last)) continue;
      for (final s in _literals(f.readAsStringSync())) {
        if (s.contains('```') || s.contains('~~~')) fenced++;
        expect(widenedFences(s), isEmpty, reason: '${f.path}: $s');
      }
    }
    expect(fenced, greaterThan(50));
  });
}
