import 'dart:io';

import 'package:test/test.dart';

/// Dart files under [dir], recursively, as paths from the package root.
List<String> _dart(String dir) => [
  for (final e in Directory(dir).listSync(recursive: true))
    if (e is File && e.path.endsWith('.dart')) e.path,
]..sort();

/// The URIs [path] imports or exports, conditional ones included.
List<String> _uris(String path) {
  final out = <String>[];
  final directive = RegExp(r'^(?:import|export)\s', multiLine: true);
  final source = File(path).readAsStringSync();
  for (final m in directive.allMatches(source)) {
    final end = source.indexOf(';', m.start);
    final text = source.substring(m.start, end);
    out.addAll(
      RegExp('[\'"]([^\'"]+)[\'"]').allMatches(text).map((u) {
        return u.group(1)!;
      }),
    );
  }
  return out;
}

/// [path] without its comments.
String _code(String path) =>
    File(path)
        .readAsLinesSync()
        .map((l) => l.replaceFirst(RegExp('//.*'), ''))
        .join('\n');

const _coreFolders = [
  'lib/src/text', 'lib/src/change', 'lib/src/state', 'lib/src/unicode', //
  'lib/src/display', 'lib/src/fold', 'lib/src/words', 'lib/src/work',
  'lib/src/highlight', 'lib/src/testing', 'lib/src/log',
];

List<String> _coreFiles() => [
  for (final d in _coreFolders) ..._dart(d),
  'lib/src/stats.dart',
  'lib/core.dart',
  'lib/testing.dart',
];

/// The names of every `show` list in [path]'s exports.
Set<String> _shown(String path) {
  final source = File(path).readAsStringSync();
  final names = <String>{};
  final export = RegExp(r'^export[^;]*?\sshow\s([^;]+);', multiLine: true);
  for (final m in export.allMatches(source)) {
    names.addAll(m.group(1)!.split(',').map((n) => n.trim()));
  }
  return names;
}

/// A.1.1's export list of core.dart, the commands of A.13.1 spelled out.
const _coreNames = {
  'CodeDocument', 'LineEnding', 'CodePos', 'CodeRange', 'LineReader', //
  'Change', 'ChangeSet', 'Assoc', 'LineSplice', 'LineSplices', 'EditEvent',
  'CodeState', 'Transaction', 'SelectionRange', 'CodeSelection', 'CaretBias',
  'History', 'ExternalHistory', 'SpecialKind', 'LineDisplay', 'cellsOf',
  'FoldKind', 'FoldRange', 'FoldRanges', 'FoldSource', 'FoldState',
  'FoldedBlock', 'KeptFold', 'LanguageProfile', 'fnv1a32', 'fnv1a32Units',
  'WordBreaker',
  'ScriptWords', 'Executor', 'Worker', 'WorkerHandle', 'SyncExecutor',
  'platformExecutor', 'debugDefaultExecutor', 'LineSpans', 'SyntaxEngine',
  'LineTokenizer', 'SyntaxFactory', 'LineEdit', 'CodeUpdate', 'CodeModel',
  'CodeModelOptions', 'Command', 'IndentUnit', 'Unit', 'insertText',
  'deleteBy', 'moveBy', 'selectAll', 'selectWordAt', 'selectLineAt',
  'insertNewlineAndIndent', 'indentLines', 'outdentLines',
  'toggleLineComment', 'transpose', 'killToLineEnd', 'yank', 'openLine',
  'moveLines', 'deleteToLineEdge', 'CodeLog', 'CodeLogLevel', 'CodeLogLine',
};

/// Part B's public names (B.9.3, B.11, B.12, B.15): all sumi.dart adds.
const _sumiNames = {
  'CodeText', 'CodeTextScope', 'CodeScrollbarBuilder', 'CodeTextController', //
  'CodePlace', 'Revealed', 'CodeTextTheme', 'SpanStyle', 'InkOnFill',
  'GutterSide', 'GutterRow', 'GutterMetrics', 'GutterColumn', 'MarkRole',
  'CodeMark', 'MarkSink', 'MarkSource', 'CodeTap', 'CodeTextStats',
  'CodeTextKeys', 'CodeKey',
};

void main() {
  // PK1.
  test('core imports no Flutter and no platform library', () {
    const banned = [
      'package:flutter/', 'dart:ui', 'dart:io', 'dart:ffi', 'package:web/', //
      'dart:js_interop',
    ];
    for (final path in _coreFiles()) {
      for (final uri in _uris(path)) {
        for (final b in banned) {
          expect(uri.startsWith(b), isFalse, reason: '$path imports $uri');
        }
        if (uri.startsWith('package:sumi/src/')) {
          final target = 'lib/src/${uri.substring(17)}';
          expect(
            _coreFiles(),
            contains(target),
            reason: '$path imports $uri outside the core',
          );
        }
      }
    }
  });

  // PK2.
  test('only the isolate executor starts an isolate', () {
    const isolateFile = 'lib/src/work/isolate_executor.dart';
    final importers = [
      for (final path in _dart('lib'))
        if (_uris(path).contains('dart:isolate')) path,
    ];
    expect(importers, [isolateFile]);
    for (final path in _dart('lib')) {
      if (path == isolateFile) continue;
      final code = _code(path);
      for (final word in ['Isolate.', 'compute(', 'RawReceivePort']) {
        expect(code.contains(word), isFalse, reason: '$path: $word');
      }
      final imports = _uris(path)
          .where((u) => u.endsWith('isolate_executor.dart'));
      if (path != 'lib/src/work/executor_io.dart') {
        expect(imports, isEmpty, reason: path);
      }
    }
  });

  // PK3.
  test('no platform file names', () {
    for (final path in _dart('lib')) {
      expect(
        RegExp(r'_(macos|linux|windows)\.dart$').hasMatch(path),
        isFalse,
        reason: path,
      );
    }
  });

  // PK4.
  test('no 64-bit typed data or wide shifts', () {
    final patterns = {
      'Int64List': RegExp(r'\b(Int64List|Uint64List)\b'),
      '64-bit accessor': RegExp(r'\b(get|set)(Int|Uint)64\b'),
      'shift past bit 31': RegExp(r'(<<|>>>?)\s*(3[2-9]|[4-9]\d)\b'),
      'literal past 32 bits': RegExp(r'\b0x[0-9a-fA-F]{9,}\b'),
      'literal past 2^53': RegExp(r'\b\d{16,}\b'),
    };
    for (final path in _dart('lib')) {
      final code = _code(path);
      for (final MapEntry(key: what, value: p) in patterns.entries) {
        expect(p.hasMatch(code), isFalse, reason: '$path: $what');
      }
    }
  });

  // PK5.
  test("the export lists are the spec's", () {
    expect(_shown('lib/core.dart'), _coreNames);
    // Every export of core.dart has a show list (A.1.1): one without
    // would export a whole file.
    final core = File('lib/core.dart').readAsStringSync();
    final exports = RegExp(
      r'^export\s[^;]*;',
      multiLine: true,
    ).allMatches(core).map((m) => m.group(0)!).toList();
    expect(exports, isNotEmpty);
    for (final e in exports) {
      expect(e, matches(RegExp(r'\sshow\s')), reason: e);
    }
    final sumi = File('lib/sumi.dart').readAsStringSync();
    expect(sumi, contains("export 'core.dart';"));
    expect(_shown('lib/sumi.dart'), _sumiNames);
  });

  // PK6.
  test('only test/vm reads files or starts isolates', () {
    for (final path in _dart('test')) {
      if (path.startsWith('test/vm/')) continue;
      for (final uri in _uris(path)) {
        expect(
          uri == 'dart:io' ||
              uri == 'dart:isolate' ||
              uri.endsWith('isolate_executor.dart'),
          isFalse,
          reason: '$path imports $uri',
        );
      }
    }
  });

  // PK7.
  test('no test library under lib', () {
    for (final path in _dart('lib')) {
      for (final uri in _uris(path)) {
        expect(uri.startsWith('package:flutter_test/'), isFalse);
        expect(uri.startsWith('package:test/'), isFalse, reason: path);
      }
    }
  });
}
