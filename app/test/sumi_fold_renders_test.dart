import 'dart:convert';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon.dart' show Daemon;
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show FileChange;
import 'package:nushi/main.dart';
import 'package:nushi/preview_find.dart' show FindSlotScope;
import 'package:nushi/preview_path.dart' show SourceButton;
import 'package:sumi/sumi.dart';

import 'fake_daemon.dart' show loadFonts;
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'preview_fixture.dart' show inPane;
import 'shown_source.dart';

// Folding in the code view, in the window, to look at (spec B.8.2): a Go
// file of nested blocks with nothing folded and the pointer away, the
// pointer over the gutter (the open chevrons show), an inner block
// folded, an outer block folded with a change mark and a find hit inside
// it, everything folded; and Markdown in Japanese and English with a
// section folded. Each at 1700 and 720 wide, in dark. Only drawn: `make
// renders TEST=test/sumi_fold_renders_test.dart RENDERS=<folder>`.

/// Invented Go: `Add` (15→27) holds an `if` (18→19) and a loop (21→24)
/// with an `if` inside; `Clear` (38→45) holds a loop and an `if`.
const _go =
    'package store\n'
    '\n'
    'import (\n'
    '\t"errors"\n'
    '\t"sync"\n'
    ')\n'
    '\n'
    '// Store keeps shelves of labelled items.\n'
    'type Store struct {\n'
    '\tmu      sync.Mutex\n'
    '\tshelves map[string][]string\n'
    '\tlimit   int\n'
    '}\n'
    '\n'
    '// Add puts an item on a shelf.\n'
    'func (s *Store) Add(shelf, item string) error {\n'
    '\ts.mu.Lock()\n'
    '\tdefer s.mu.Unlock()\n'
    '\tif len(s.shelves[shelf]) >= s.limit {\n'
    '\t\treturn errors.New("shelf is full")\n'
    '\t}\n'
    '\tfor _, have := range s.shelves[shelf] {\n'
    '\t\tif have == item {\n'
    '\t\t\treturn nil\n'
    '\t\t}\n'
    '\t}\n'
    '\ts.shelves[shelf] = append(s.shelves[shelf], item)\n'
    '\treturn nil\n'
    '}\n'
    '\n'
    '// Count tells how many items a shelf holds.\n'
    'func (s *Store) Count(shelf string) int {\n'
    '\ts.mu.Lock()\n'
    '\tdefer s.mu.Unlock()\n'
    '\treturn len(s.shelves[shelf])\n'
    '}\n'
    '\n'
    '// Clear trims every shelf over the limit.\n'
    'func (s *Store) Clear() {\n'
    '\ts.mu.Lock()\n'
    '\tdefer s.mu.Unlock()\n'
    '\tfor name, items := range s.shelves {\n'
    '\t\tif len(items) > s.limit {\n'
    '\t\t\ts.shelves[name] = items[:s.limit]\n'
    '\t\t}\n'
    '\t}\n'
    '}\n'
    '\n'
    '// Shelves lists the shelf names in order.\n'
    'func (s *Store) Shelves() []string {\n'
    '\tnames := make([]string, 0, len(s.shelves))\n'
    '\tfor name := range s.shelves {\n'
    '\t\tnames = append(names, name)\n'
    '\t}\n'
    '\tsort.Strings(names)\n'
    '\treturn names\n'
    '}\n'
    '\n'
    'func newStore(limit int) *Store {\n'
    '\treturn &Store{shelves: map[string][]string{}, limit: limit}\n'
    '}\n';

/// The last commit's Go: line 43 (inside `Clear`) and line 19 differ.
final String _goBase = _go
    .replaceFirst('items[:s.limit]', 'items[:0]')
    .replaceFirst('"shelf is full"', '"full"');

/// Invented Markdown in Japanese and English, its second section folded.
const _notes =
    '# 読み込み\n'
    '\n'
    '日本語の文と English words が一つの行に入る。\n'
    '\n'
    '## 二つ目の章\n'
    '\n'
    '- 東京 and 京, 二つの名前\n'
    '- `value` は数字: 42\n'
    '\n'
    '## 後書き\n'
    '\n'
    '次の行は小さい English line で止まる。\n';

/// The window with [name] open read-only in the Files pane, [width]
/// wide, in dark, its fold ranges and highlighting in.
Future<Daemon> _open(
  WidgetTester tester,
  String name,
  String text,
  double width, {
  String? base,
}) async {
  await cjkFallback();
  final (d, _) = await openEditor(
    tester,
    {name: utf8.encode(text)},
    open: [name],
    width: width,
    brightness: Brightness.dark,
    readOnly: {name},
    fileDiffs: {
      if (base != null)
        '/Users/me/nushi/$name': FileChange(
          path: name,
          status: 'modified',
          oldText: base,
        ),
    },
  );
  if (name.endsWith('.md')) {
    await tester.tap(inPane(find.byType(SourceButton)));
    await tester.pumpAndSettle();
  }
  await flushWork(tester);
  await settleSpans(tester);
  expect(shownController(tester).foldRanges.length, greaterThan(0));
  return d;
}

/// The fold states of the Go file, each a name and what brings it on.
final Map<String, Future<void> Function(WidgetTester, CodeTextController)>
_states = {
  'open': (_, _) async {},
  'hover': (tester, c) async {
    // The pointer over the gutter, on a line with no range: the open
    // chevrons show.
    final row = c.globalRectOfLines(30, 30)!;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(Offset(row.left - 30, row.center.dy));
    await tester.pumpAndSettle();
  },
  'inner': (tester, c) async {
    expect(c.fold(21), isTrue);
  },
  'outer': (tester, c) async {
    // Find on "limit": the current match on line 11, two hits inside
    // Clear (38→45), whose line 43 changed.
    tester
          .element(find.byType(CodeText))
          .findAncestorWidgetOfExactType<FindSlotScope>()!
          .slot
          .view!
      ..open()
      ..query = 'limit';
    await tester.pumpAndSettle();
    expect(c.fold(38), isTrue);
    // Brought into sight in a narrow window, where it is below.
    final at = c.document.lineStart(36);
    c.reveal(CodeRange(at, at));
  },
  'all': (tester, c) async {
    c.foldAll();
  },
};

void main() {
  setUpAll(loadFonts);
  rendersOnly();

  for (final width in [1700.0, 720.0]) {
    final w = width.toInt();
    for (final MapEntry(key: state, value: bring) in _states.entries) {
      renderTest('store.go $state, $w wide, dark', (tester) async {
        final d = await _open(tester, 'store.go', _go, width, base: _goBase);
        final c = shownController(tester);
        await bring(tester, c);
        await tester.pumpAndSettle();
        expectTextInside(tester, width);
        await render(tester, find.byType(NushiApp), 'after/go_${state}_$w');
        await endEditor(tester, d);
      }, variant: onMac);
    }

    renderTest('notes.md with a section folded, $w wide, dark', (tester) async {
      final d = await _open(tester, 'notes.md', _notes, width);
      final c = shownController(tester);
      expect(c.fold(4), isTrue);
      await tester.pumpAndSettle();
      expectTextInside(tester, width);
      await render(tester, find.byType(NushiApp), 'after/notes_folded_$w');
      await endEditor(tester, d);
    }, variant: onMac);
  }
}
