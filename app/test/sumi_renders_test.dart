import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/source_view.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/main.dart';
import 'package:nushi/preview/preview_path.dart' show SourceButton;

import 'fake_daemon.dart' show loadFonts;
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'preview_fixture.dart' show inPane;
import 'shown_source.dart';

// The read-only source in the window, to look at side by side: SourceView
// (before/) and sumi's code view (after/), a Go file, Markdown in Japanese
// and English, JSON shown pretty and a line of 10,000 characters, each at
// 1700 and 720 wide, in dark. Only drawn: `make renders
// TEST=test/sumi_renders_test.dart RENDERS=<folder>`, with before/ and
// after/ made in it first.

/// Invented files, read-only in the Files pane.
final Map<String, String> _files = {
  'reader.go':
      'package sample\n'
      '\n'
      '// Reader counts what it is given.\n'
      'type Reader struct {\n'
      '\tcount int\n'
      '\tlabel string // shown in the title\n'
      '}\n'
      '\n'
      'func (r *Reader) Add(width int, label string) int {\n'
      '\tif width > 2 {\n'
      '\t\tr.count += width\n'
      '\t}\n'
      '\treturn r.count\n'
      '}\n',
  'notes.md':
      '# 読み込み\n'
      '\n'
      '日本語の文と English words が一つの行に入る。\n'
      '\n'
      '- 東京 and 京, 二つの名前\n'
      '- `value` は数字: 42\n'
      '\n'
      '次の行は小さい English line で止まる。\n',
  'data.json': '{"name":"sample","count":3,"items":[1,2,3],"on":true}',
  'long.txt': 'first line\n${'abcdefghij' * 1000}\nlast line\n',
};

/// Waits for SourceView's highlighting, off the UI thread on the real
/// clock, or the code view's, on the test's executor.
Future<void> _highlighted(WidgetTester tester) async {
  if (codeTextReadOnly) {
    await settleSpans(tester);
    return;
  }
  int spans() {
    var n = 0;
    for (final r in tester.widgetList<RichText>(
      find.descendant(
        of: find.byType(SourceView),
        matching: find.byType(RichText),
      ),
    )) {
      r.text.visitChildren((_) {
        n++;
        return true;
      });
    }
    return n;
  }

  final plain = spans();
  await untilReal(
    tester,
    () => spans() > plain,
    limit: const Duration(seconds: 5),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadFonts);
  rendersOnly();

  for (final width in [1700.0, 720.0]) {
    for (final MapEntry(key: name, value: text) in _files.entries) {
      renderTest('the read-only $name, ${width.toInt()} wide, dark', (
        tester,
      ) async {
        await cjkFallback();
        final (d, _) = await openEditor(
          tester,
          {name: utf8.encode(text)},
          open: [name],
          width: width,
          brightness: Brightness.dark,
          readOnly: {name},
        );
        if (name.endsWith('.md')) {
          await tester.tap(inPane(find.byType(SourceButton)));
          await tester.pumpAndSettle();
        }
        expect(shownView, findsOne);
        if (!name.endsWith('.txt')) await _highlighted(tester);
        expectTextInside(tester, width);
        final stage = codeTextReadOnly ? 'after' : 'before';
        await render(
          tester,
          find.byType(NushiApp),
          '$stage/${name.replaceAll('.', '_')}_${width.toInt()}',
        );
        await endEditor(tester, d);
      }, variant: macCodeViews);
    }
  }
}
