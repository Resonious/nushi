import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/hover_card.dart';
import 'package:nushi/editor/blame.dart';
import 'package:nushi/editor/blame_column.dart';
import 'package:nushi/editor/blame_gutter.dart';
import 'package:nushi/editor/change_mark_column.dart';
import 'package:nushi/editor/change_marks.dart' show ChangeCard;
import 'package:nushi/editor/find_marks.dart';
import 'package:nushi/editor/sumi_view.dart';
import 'package:nushi/editor/syntax_spans.dart';
import 'package:nushi/files/file_places.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/preview/preview_find.dart' show FindSlot, FindSlotScope;
import 'package:nushi/settings/settings.dart' show showWhitespace;
import 'package:sumi/sumi.dart';

import 'blame_cells_test.dart' show blameRun;
import 'harness.dart';
import 'shown_source.dart';

// The code view a read-only file shows in (sumi's CodeText): its text,
// language and flags, its gutter columns, a re-read, its find and where
// it opens.

const _go =
    'package sample\n'
    '\n'
    'func reader(count int) int {\n'
    '\tif count > 2 {\n'
    '\t\treturn count\n'
    '\t}\n'
    '\treturn 0\n'
    '}\n';

/// Something inside the view, below the scope it puts above its text.
final Finder _inside = find
    .descendant(of: find.byType(CodeText), matching: find.byType(Focus))
    .first;

CodeText _view(WidgetTester tester) =>
    tester.widget<CodeText>(find.byType(CodeText));

CodeTextController _controller(WidgetTester tester) => _view(tester).controller;

/// [view] in a plain app, under a find slot when [slot] is given.
Future<void> _show(WidgetTester tester, Widget view, {FindSlot? slot}) =>
    tester.pumpWidget(
      themed(slot == null ? view : FindSlotScope(slot: slot, child: view)),
    );

void main() {
  testWidgets("shows the file read-only in sumi's view, its language from "
      'its name, its flags passed on', (tester) async {
    await _show(
      tester,
      const CodeTextView(
        _go,
        path: '/work/sample/reader.go',
        wrap: false,
        tabSize: 2,
        guides: true,
        pastEnd: true,
        padding: EdgeInsets.fromLTRB(28, 22, 28, 28),
      ),
    );
    expect(shownSource(tester), _go);
    final view = _view(tester);
    final c = view.controller;
    expect(c.readOnly, isTrue);
    expect(c.language, 'go');
    expect(c.syntax, same(nushiSyntax));
    expect(c.tabSize, 2);
    expect(view.wrap, isFalse);
    expect(view.indentGuides, isTrue);
    expect(view.scrollPastEnd, isTrue);
    expect(view.whitespace, isFalse);
    expect(view.padding, const EdgeInsets.fromLTRB(28, 22, 28, 28));
    expect(view.semanticsLabel, 'reader.go');
    expect(view.gutters, isEmpty);
    expect(view.marks, isEmpty, reason: 'no find without a slot');
    expect(CodeText.readOnlyAt(tester.element(_inside)), isTrue);
    showWhitespace.value = true;
    await tester.pump();
    expect(_view(tester).whitespace, isTrue);
  });

  testWidgets('JSON shows pretty-printed, with no marks or Blame: its lines '
      "aren't the file's", (tester) async {
    await _show(
      tester,
      CodeTextView(
        '{"name":"sample","count":2}',
        path: '/work/sample/settings.json',
        base: '{"name":"sample"}',
        blame: BlameShown(Blamed.nothing, onOpen: (_) {}),
      ),
    );
    expect(shownSource(tester), contains('\n  "count": 2'));
    expect(_view(tester).gutters, isEmpty);
  });

  testWidgets('a base gives change marks after the numbers, Blame a column '
      'before them; a rebuild keeps the same list', (tester) async {
    final blamed = Blamed([
      blameRun(
        1,
        8,
        'feedface' * 5,
        'Ada Example',
        const Duration(days: 3),
        'Add the reader',
      ),
    ], _go);
    Widget view(String base) => CodeTextView(
      _go,
      path: '/work/sample/reader.go',
      base: base,
      blame: BlameShown(blamed, onOpen: (_) {}),
    );
    final base = _go.replaceFirst('return 0', 'return 1');
    await _show(tester, view(base));
    final gutters = _view(tester).gutters;
    expect(gutters.map((g) => g.runtimeType), [BlameColumn, ChangeMarkColumn]);
    final marks = gutters[1] as ChangeMarkColumn;
    expect(marks.cells[6], isNotNull, reason: 'the changed line');
    expect(marks.cells[5], isNull);
    expect((gutters[0] as BlameColumn).cells, hasLength(greaterThan(0)));
    // In the view: the run's Blame entry, and the changed line's target,
    // which opens its card.
    expect(
      find.descendant(
        of: find.byType(CodeText),
        matching: find.byType(BlameEntry),
      ),
      findsOne,
    );
    final target = find.descendant(
      of: find.byType(CodeText),
      matching: find.byType(HoverCard),
    );
    expect(target, findsOne);
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(find.byType(ChangeCard), findsOne);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    await _show(tester, view(base));
    expect(identical(_view(tester).gutters, gutters), isTrue);
    // Another base: the same columns, new marks.
    await _show(tester, view(_go));
    expect(identical(_view(tester).gutters, gutters), isTrue);
    expect(marks.cells, isEmpty);
  });

  testWidgets('a change on disk is read into the same view, its caret '
      'and selection kept; another file is a view of its own', (tester) async {
    await _show(tester, const CodeTextView(_go, path: '/work/sample/a.go'));
    final c = _controller(tester);
    final at = c.document.lineStart(6);
    c.selection = CodeSelection.single(SelectionRange(at, at + 7));
    const more = '// a note added on top\n$_go';
    await _show(tester, const CodeTextView(more, path: '/work/sample/a.go'));
    expect(identical(_controller(tester), c), isTrue);
    expect(shownSource(tester), more);
    expect(c.document.lineAt(c.selection.primary.start), 7);
    expect(c.selectedText, '\treturn');
    await _show(tester, const CodeTextView(more, path: '/work/sample/b.go'));
    expect(identical(_controller(tester), c), isFalse);
    expect(_controller(tester).selection.primary.start, 0);
  });

  testWidgets('⌘F finds in every line: the current match is selected and '
      'marked current, and stays selected when the bar closes', (tester) async {
    final slot = FindSlot();
    await _show(
      tester,
      const CodeTextView(_go, path: '/work/sample/reader.go'),
      slot: slot,
    );
    final c = _controller(tester);
    final marks = _view(tester).marks;
    expect(marks.single, isA<FindMarks>());
    // ⌘F with the view focused opens the bar.
    tester
        .widget<Focus>(
          find
              .descendant(
                of: find.byType(CodeText),
                matching: find.byType(Focus),
              )
              .first,
        )
        .focusNode!
        .requestFocus();
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyF, cmd: true);
    final f = slot.view!;
    expect(f.query, '');
    f.query = 'return';
    await tester.pumpAndSettle();
    expect(f.count, '1 of 2');
    final first = c.document.lineStart(4) + 2;
    expect(c.selection.primary, SelectionRange(first, first + 6));
    final sink = _Sink();
    marks.single.collect(4, 0, 100, sink);
    expect(sink.marks, [const CodeMark(2, 8, MarkRole.current)]);
    f.step(1);
    await tester.pumpAndSettle();
    final second = c.document.lineStart(6) + 1;
    expect(c.selection.primary, SelectionRange(second, second + 6));
    f.close();
    await tester.pumpAndSettle();
    expect(c.selectedText, 'return');
    expect(identical(_view(tester).marks, marks), isTrue);
  });

  testWidgets('a re-read with the bar open looks again', (tester) async {
    final slot = FindSlot();
    await _show(
      tester,
      const CodeTextView(_go, path: '/work/sample/reader.go'),
      slot: slot,
    );
    final f = slot.view!
      ..open()
      ..query = 'count';
    await tester.pumpAndSettle();
    expect(f.count, '1 of 3');
    await _show(
      tester,
      CodeTextView(
        _go.replaceFirst('return count', 'return count + count'),
        path: '/work/sample/reader.go',
      ),
      slot: slot,
    );
    await tester.pumpAndSettle();
    expect(f.count, '1 of 4');
  });

  // The language goes to sumi by its grammar's key, which its fold
  // profiles know (`md` is `markdown`): a Markdown file's headings fold.
  testWidgets('a Markdown file named .md folds at its headings', (
    tester,
  ) async {
    await _show(
      tester,
      const CodeTextView(
        '# Title\n\ntext\n\n## Part\n\nmore\n',
        path: '/work/sample/notes.md',
      ),
    );
    final c = _controller(tester);
    (debugDefaultExecutor! as SyncExecutor).flush();
    await tester.pump();
    expect(c.language, 'markdown');
    expect(c.foldRanges.startingAt(4)?.kind, FoldKind.heading);
  });

  testWidgets("its fold ranges come once the executor's work is flushed, "
      'with no real isolate', (tester) async {
    await _show(tester, const CodeTextView(_go, path: '/work/sample/a.go'));
    final c = _controller(tester);
    (debugDefaultExecutor! as SyncExecutor).flush();
    await tester.pump();
    expect(c.foldRanges.length, greaterThan(0));
  });

  testWidgets('in the Files pane it opens where the file was left: top line '
      'and caret', (tester) async {
    final chat = ChatState('c', '/work/sample');
    const path = '/work/sample/reader.go';
    expect(placeOpening(chat, path), isNull);
    expect(placeOpening(null, path), isNull);
    final c = CodeTextController(_go, readOnly: true);
    followPlace(chat, path, c);
    c.selection = CodeSelection.caret(c.document.lineStart(4) + 2);
    expect(placeOf(chat, path), const FilePlace(line: 4, column: 2));
    leavePlace(chat, path, c);
    c.dispose();
    expect(placeOf(chat, path), const FilePlace(line: 4, column: 2));
    expect(placeOpening(chat, path), const CodePlace(line: 4, column: 2));
    final again = CodeTextController(
      _go,
      readOnly: true,
      place: placeOpening(chat, path),
    );
    addTearDown(again.dispose);
    expect(again.place, const CodePlace(line: 4, column: 2));
    // Outside the Files pane nothing is kept.
    followPlace(null, path, again);
    leavePlace(null, path, again);
  });
}

final class _Sink implements MarkSink {
  final marks = <CodeMark>[];

  @override
  void add(CodeMark mark) => marks.add(mark);
}
