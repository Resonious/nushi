import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/transcript_find.dart' show FindBar;
import 'package:nushi/editor/file_edit.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/main.dart';
import 'package:nushi/preview/preview_path.dart' show SourceButton;
import 'package:nushi/settings/settings.dart';
import 'package:nushi/settings/settings_rows.dart' show SettingsPage;
import 'package:nushi/window/place.dart' show SettingsSection;

import 'fake_daemon.dart' show loadFonts;
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'preview_fixture.dart' show inPane;
import 'settings_harness.dart';
import 'shown_source.dart' show cjkFallback;

// The file being edited in the window, to look at side by side: re_editor
// (before/) and sumi's editor with the switch on (after/), at 1700 and
// 720 wide, in dark: a Go file with the caret mid-line, a selection over
// three lines, a Japanese composition, a folded block (the new editor
// only; re_editor does not fold) and the find bar on a hit; Markdown in
// Japanese and English; the Settings row of the switch. Only drawn:
// `make renders TEST=test/sumi_edit_renders_test.dart RENDERS=<folder>`.

/// An invented Go file: a block to fold, Japanese in a string.
const _go =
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
    '}\n'
    '\n'
    'func main() {\n'
    '\tr := &Reader{label: "日本語のラベル"}\n'
    '\tprintln(r.Add(3, "three"))\n'
    '}\n';

/// Invented Markdown in Japanese and English.
const _md =
    '# 読み込み\n'
    '\n'
    '日本語の文と English words が一つの行に入る。\n'
    '\n'
    '- 東京 and 京, 二つの名前\n'
    '- `value` は数字: 42\n'
    '\n'
    '次の行は小さい English line で止まる。\n';

/// What each Go scene does once the file shows, focused.
final Map<String, Future<void> Function(WidgetTester, FileEdit)> _scenes = {
  'caret': (tester, e) async {
    placeCaret(e, 8, 18);
    await tester.pump();
  },
  'selection': (tester, e) async {
    placeCaret(e, 8, 5, toLine: 10, toColumn: 9);
    await tester.pump();
  },
  'composing': (tester, e) async {
    placeCaret(e, 12, 8);
    await tester.pump();
    await composeIn(tester, e, 'にほんご');
  },
  'folded': (tester, e) async {
    if (e.code case final c?) expect(c.fold(9), isTrue);
    placeCaret(e, 12, 1);
    await tester.pump();
  },
  'find': (tester, e) async {
    placeCaret(e, 0, 0);
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyF, cmd: true);
    await tester.enterText(
      find.descendant(
        of: find.byType(FindBar),
        matching: find.byType(EditableText),
      ),
      'count',
    );
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
  },
};

/// Writes the window as `<stage>/<name>.png`, the stage by the engine.
Future<void> _render(WidgetTester tester, String name) async {
  final stage = onNewEngine ? 'after' : 'before';
  if (rendersDir case final dir?) {
    Directory('$dir/$stage').createSync(recursive: true);
  }
  await render(tester, find.byType(NushiApp), '$stage/$name');
}

void main() {
  setUpAll(loadFonts);
  rendersOnly();

  for (final width in [1700.0, 720.0]) {
    final w = width.toInt();
    for (final MapEntry(key: scene, value: act) in _scenes.entries) {
      renderTest('main.go, $scene, $w wide, dark', (tester) async {
        await cjkFallback();
        final (d, _) = await openEditor(
          tester,
          {'main.go': utf8.encode(_go)},
          width: width,
          brightness: Brightness.dark,
        );
        final e = editOf(d);
        await tapEditor(tester);
        await highlightedIn(tester, e);
        await act(tester, e);
        await tester.pump();
        expectTextInside(tester, width);
        await _render(tester, 'go_${scene}_$w');
        await endEditor(tester, d);
      }, variant: onMacEngines);
    }

    renderTest('notes.md, $w wide, dark', (tester) async {
      await cjkFallback();
      final (d, _) = await openEditor(
        tester,
        {'notes.md': utf8.encode(_md)},
        open: const ['notes.md'],
        width: width,
        brightness: Brightness.dark,
      );
      final source = inPane(find.byType(SourceButton));
      if (source.evaluate().isNotEmpty) {
        await tester.tap(source);
        await tester.pumpAndSettle();
      }
      final e = editOf(d, 'notes.md');
      await tapEditor(tester);
      placeCaret(e, 2, 6);
      await tester.pump();
      await highlightedIn(tester, e);
      expectTextInside(tester, width);
      await _render(tester, 'notes_md_$w');
      await endEditor(tester, d);
    }, variant: onMacEngines);

    renderTest('the switch in Settings, $w wide, dark', (tester) async {
      final on = onNewEngine;
      final d = await pumpSettingsApp(
        tester,
        settingsFake(),
        SettingsSection.appearance,
        size: Size(width, 1000),
      );
      newCodeEditor.value = on ? null : false;
      final row = find.text('New code editor');
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find
            .descendant(
              of: find.byType(SettingsPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expectTextInside(tester, width);
      await _render(tester, 'settings_switch_$w');
      await closeView(tester, d);
    }, variant: onMacEngines);
  }
}
