import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/change_marks.dart' show markBar, markGap;
import 'package:nushi/editor/source_editor.dart';
import 'package:nushi/editor/source_spans.dart';
import 'package:nushi/editor/source_view.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/theme/theme.dart';
import 'package:re_editor/re_editor.dart';

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'shown_source.dart';

/// The editor's and the source view's code style.
TextStyle _code(BuildContext context) {
  final theme = NushiTheme.of(context);
  return theme.code(theme.t.text, size: 12);
}

/// Where the character at [offset] in [line] starts, drawn as
/// [tabStops] makes it with its strut, in columns.
double _at(String line, int offset, {int size = 4}) {
  const style = TextStyle(fontFamily: NushiTheme.codeFont, fontSize: 12);
  final column = columnWidth(style, TextScaler.noScaling);
  final p = TextPainter(
    text: TextSpan(
      style: style,
      children: tabStops(
        [TextSpan(text: line)],
        fontSize: 12,
        column: column,
        tabSize: size,
      ),
    ),
    textDirection: TextDirection.ltr,
    strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
  )..layout();
  final box = p.getBoxesForSelection(
    TextSelection(baseOffset: offset, extentOffset: offset + 1),
  );
  p.dispose();
  return box.first.left / column;
}

/// The source view's line holding [text].
RenderParagraph _sourceLine(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(
      find.textContaining(text, findRichText: true).first,
    );

/// Where a click [columns] columns into the code view's line holding
/// [text] puts the caret: its offset in the line. A tab's stops show as
/// the columns a click past it lands in.
Future<int> _clicked(WidgetTester tester, String text, double columns) async {
  final c = shownController(tester);
  final row = lineOf(tester, text);
  await tester.tapAt(
    Offset(row.left + columns * codeColumn(tester), row.center.dy),
    kind: PointerDeviceKind.mouse,
  );
  // Past the double-click's wait, so the next click is a click of its own.
  await tester.pump(const Duration(seconds: 1));
  final head = c.selection.primary.head;
  return head - c.document.lineStart(c.document.lineAt(head));
}

/// SourceView's tab stops at each tab size: its first glyph after a tab.
Future<void> _sourceStops(WidgetTester tester) async {
  final context = tester.element(find.byType(SourceView));
  final column = columnWidth(
    DefaultTextStyle.of(context).style.merge(_code(context)),
    TextScaler.noScaling,
  );
  double sourceX(int offset) {
    final p = _sourceLine(tester, 'if p.x');
    double left(int at) => p
        .getBoxesForSelection(
          TextSelection(baseOffset: at, extentOffset: at + 1),
        )
        .first
        .left;
    return (left(offset) - left(0)) / column;
  }

  for (final size in tabSizes) {
    tabSize.value = size;
    await tester.pump();
    expect(sourceX(1), closeTo(size, 0.01), reason: '$size');
  }
}

/// The editor's laid-out line [index].
CodeLineRenderParagraph _editorLine(WidgetTester tester, int index) => tester
    .widget<DefaultCodeLineNumber>(find.byType(DefaultCodeLineNumber))
    .notifier
    .value!
    .paragraphs
    .firstWhere((p) => p.index == index);

/// Where a click [columns] columns into line [line] of the new engine's
/// editor puts the caret: its column. Past the double click's wait, so
/// the next click is one of its own.
Future<int> _editorClicked(
  WidgetTester tester,
  int line,
  double columns,
) async {
  final c = sumiController(tester);
  final rect = c.globalRectOfLines(line, line)!;
  await tester.tapAt(
    Offset(
      rect.left + columns * codeColumn(tester),
      rect.top + codeLineHeight(tester) / 2,
    ),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump(const Duration(seconds: 1));
  final head = c.selection.primary.head;
  return head - c.document.lineStart(c.document.lineAt(head));
}

Future<void> _copy(WidgetTester tester) async {
  await press(tester, LogicalKeyboardKey.keyC, cmd: true, settle: false);
}

void main() {
  setUpAll(loadFonts);

  test('a tab reaches the next stop of four columns, or of 2 or 8 (Tab '
      'size)', () {
    expect(defaultTabSize, 4);
    expect(tabSize.value, 4, reason: 'four at first');
    expect(
      [for (var c = 0; c < 9; c++) tabColumns(c, 4)],
      [
        4, 3, 2, 1, 4, 3, 2, 1, 4, //
      ],
    );
    expect([for (var c = 0; c < 5; c++) tabColumns(c, 2)], [2, 1, 2, 1, 2]);
    expect(
      [for (var c = 0; c < 9; c++) tabColumns(c, 8)],
      [8, 7, 6, 5, 4, 3, 2, 1, 8],
    );
    for (final size in tabSizes) {
      expect(_at('\tx', 1, size: size), closeTo(size, 0.01));
      expect(_at('ab\tc', 3, size: size), closeTo(size == 2 ? 4 : size, 0.01));
      // A wide character then a tab: to the stop after its two columns
      // (its run's size; how wide a fallback font draws it is its own).
      final runs = tabStops(
        [const TextSpan(text: '漢\tx')],
        fontSize: 10,
        column: 6,
        tabSize: size,
      );
      expect(
        runs.firstWhere((r) => r.text == '\t').style!.fontSize,
        10 * tabColumns(2, size),
      );
    }
    // At the start of a line, and after another.
    expect(_at('\tx', 1), closeTo(4, 0.01));
    expect(_at('\t\tx', 2), closeTo(8, 0.01));
    // Mid-line: to the next multiple of four, wherever it starts.
    expect(_at('ab\tc', 3), closeTo(4, 0.01));
    expect(_at('abc\tc', 4), closeTo(4, 0.01));
    expect(_at('abcd\tc', 5), closeTo(8, 0.01));
    expect(_at('a\tb\tc', 4), closeTo(8, 0.01));
    // A wide character takes two columns.
    expect(columnsOf('漢'.codeUnitAt(0)), 2);
    expect(columnsOf('é'.codeUnitAt(0)), 1);
  });

  test('the text stays as it is, its tabs real', () {
    final runs = tabStops(
      [
        const TextSpan(text: '\tx\t'),
        const TextSpan(
          text: 'y',
          style: TextStyle(color: Color(0xFF00FF00)),
        ),
        const TextSpan(text: '\tz'),
      ],
      fontSize: 10,
      column: 6,
      tabSize: 4,
    );
    expect(TextSpan(children: runs).toPlainText(), '\tx\ty\tz');
    // Columns 0, 5 and 9: to 4, 8 and 12, each its own size.
    expect(
      [
        for (final r in runs)
          if (r.text == '\t') r.style!.fontSize,
      ],
      [40, 30, 30],
    );
    expect(runs[3].style!.color, const Color(0xFF00FF00));
  });

  for (final wrap in [true, false]) {
    testWidgets('the source view draws tabs to their stops, wrap $wrap', (
      tester,
    ) async {
      viewport(tester, const Size(900, 600));
      await tester.pumpWidget(
        themed(readOnlyView(tabbed, path: 'main.go', wrap: wrap)),
      );
      await tester.pump();
      if (codeTextReadOnly) {
        // A click just past a stop lands after the tab that reaches it.
        expect(await _clicked(tester, 'if p.x', 4.2), 1);
        expect(await _clicked(tester, 'if p.x', 3.4), 1);
        // '\tlabel' ends at column 9; its tab goes to 12.
        expect(await _clicked(tester, '\tlabel', 12.2), 7);
        // Two tabs and 20 characters to column 28, the tab to 32.
        expect(await _clicked(tester, 'Println', 8.2), 2);
        expect(await _clicked(tester, 'Println', 32.2), 23);
        // A line is one row, as one without tabs.
        final c = shownController(tester);
        expect(rowsOf(tester, c.document.lineAt(c.selection.primary.head)), 1);
        return;
      }
      final context = tester.element(find.byType(SourceView));
      final column = columnWidth(
        DefaultTextStyle.of(context).style.merge(_code(context)),
        TextScaler.noScaling,
      );
      // Where each character starts, from where the line does.
      double x(RenderParagraph p, int offset) {
        double left(int at) => p
            .getBoxesForSelection(
              TextSelection(baseOffset: at, extentOffset: at + 1),
            )
            .first
            .left;
        return (left(offset) - left(0)) / column;
      }

      expect(x(_sourceLine(tester, 'if p.x'), 1), closeTo(4, 0.01));
      // '\tlabel' ends at column 9; its tab goes to 12.
      expect(x(_sourceLine(tester, '\tlabel'), 7), closeTo(12, 0.01));
      final call = _sourceLine(tester, 'Println');
      // Two tabs and 20 characters to column 28, the tab to 32.
      expect(x(call, 2), closeTo(8, 0.01));
      expect(x(call, 23), closeTo(32, 0.01));
      // A line is as high as one without tabs.
      expect(call.size.height, _sourceLine(tester, 'package').size.height);
      if (!wrap) {
        // The run-on width holds the widened line.
        expect(
          call.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(call.size.width),
        );
      }
    }, variant: macCodeViews);
  }

  for (final wrap in [true, false]) {
    testWidgets('a very long line keeps its stops in the source view, wrap '
        '$wrap', (tester) async {
      // A tab, 3000 characters to column 3004, a tab to 3008.
      final long = '\t${'x' * 3000}\tend';
      double width(Iterable<Rect> boxes, double column) =>
          boxes.fold(0.0, (w, r) => w + r.width) / column;

      viewport(tester, const Size(900, 600));
      await tester.pumpWidget(
        themed(readOnlyView('$long\n', path: 'a.txt', wrap: wrap)),
      );
      await tester.pump();
      if (codeTextReadOnly) {
        if (!wrap) {
          // Scrolled to it, a click past column 3008 lands after the tab.
          final col = codeColumn(tester);
          final across = shownAcross(tester)..jumpTo(2900 * col);
          await tester.pump();
          final shown = across.pixels / col;
          expect(await _clicked(tester, 'xxx', 3008.2 - shown), 3002);
          expect(await _clicked(tester, 'xxx', 3007.4 - shown), 3002);
        }
      } else {
        final context = tester.element(find.byType(SourceView));
        final column = columnWidth(
          DefaultTextStyle.of(context).style.merge(_code(context)),
          TextScaler.noScaling,
        );
        final source = _sourceLine(tester, 'xxx');
        expect(
          width(
            source
                .getBoxesForSelection(
                  const TextSelection(baseOffset: 3001, extentOffset: 3002),
                )
                .map((b) => b.toRect()),
            column,
          ),
          closeTo(4, 0.01),
        );
      }
    }, variant: macCodeViews);
  }

  for (final wrap in [true, false]) {
    testWidgets('a very long line keeps its stops in the editor, wrap '
        '$wrap', (tester) async {
      // A tab, 3000 characters to column 3004, a tab to 3008.
      final long = '\t${'x' * 3000}\tend';
      double width(Iterable<Rect> boxes, double column) =>
          boxes.fold(0.0, (w, r) => w + r.width) / column;

      wrapLines.value = wrap;
      final (d, _) = await openEditor(tester, {
        'main.go': utf8.encode('package main\n$long\n'),
      });
      if (onNewEngine) {
        final c = sumiController(tester);
        final rows = c.globalRectOfLines(1, 1)!.height / codeLineHeight(tester);
        expect(rows.round() > 1, wrap);
        if (!wrap) {
          // Scrolled to it, a click past column 3008 lands after the tab.
          final col = codeColumn(tester);
          final across =
              tester
                  .stateList<ScrollableState>(
                    find.descendant(
                      of: editorView,
                      matching: find.byType(Scrollable),
                    ),
                  )
                  .map((s) => s.position)
                  .firstWhere((p) => p.axis == Axis.horizontal)
                ..jumpTo(2960 * col);
          await tester.pump();
          final shown = across.pixels / col;
          expect(await _editorClicked(tester, 1, 3008.2 - shown), 3002);
          expect(await _editorClicked(tester, 1, 3007.4 - shown), 3002);
        }
      } else {
        final editorColumn = columnWidth(
          _code(tester.element(find.byType(SourceEditor))),
          TextScaler.noScaling,
        );
        final line = _editorLine(tester, 1);
        expect(
          width(
            line.getRangeRects(const TextRange(start: 3001, end: 3002)),
            editorColumn,
          ),
          closeTo(4, 0.01),
        );
        if (wrap) {
          expect(line.height, greaterThan(line.preferredLineHeight));
        } else {
          final end = line.getOffset(const TextPosition(offset: 3002))!;
          // Linux's font metrics put it a little further off.
          expect(
            end.dx / editorColumn,
            closeTo(3008, Platform.isMacOS ? 0.05 : 0.1),
          );
        }
      }
      await endEditor(tester, d);
    }, variant: onMacEngines);
  }

  testWidgets('Tab size moves the stops as it changes, in the source view', (
    tester,
  ) async {
    viewport(tester, const Size(900, 600));
    await tester.pumpWidget(
      themed(
        ValueListenableBuilder(
          valueListenable: tabSize,
          builder: (context, size, _) =>
              readOnlyView(tabbed, path: 'main.go', wrap: false, tabSize: size),
        ),
      ),
    );
    await tester.pump();
    if (codeTextReadOnly) {
      for (final size in tabSizes) {
        tabSize.value = size;
        await tester.pump();
        expect(
          await _clicked(tester, 'if p.x', size + 0.2),
          1,
          reason: '$size',
        );
        expect(
          await _clicked(tester, 'if p.x', size * 0.9),
          1,
          reason: '$size',
        );
      }
    } else {
      await _sourceStops(tester);
    }
  }, variant: macCodeViews);

  testWidgets('Tab size moves the stops as it changes in the same editor, '
      'its edits kept and nothing written', (tester) async {
    final (d, fake) = await openEditor(tester, {
      'main.go': utf8.encode(tabbed),
    });
    final e = editOf(d);
    final editor = tester.state(editorView);
    await typeIn(tester, e, 'x');
    final writes = fake.writes.length;
    // Line 13's first tab ends at the stop: a click just past it lands
    // after it, one in its far half too.
    Future<void> stopsAt(int size) async {
      if (onNewEngine) {
        expect(await _editorClicked(tester, 13, size + 0.2), 1);
        expect(await _editorClicked(tester, 13, size * 0.9), 1);
        return;
      }
      final editorColumn = columnWidth(
        _code(tester.element(find.byType(SourceEditor))),
        TextScaler.noScaling,
      );
      final x =
          _editorLine(tester, 13).getOffset(const TextPosition(offset: 1))!.dx /
          editorColumn;
      expect(x, closeTo(size, 0.01));
    }

    await stopsAt(4);
    for (final size in [8, 2, 4]) {
      tabSize.value = size;
      await tester.pump();
      await stopsAt(size);
      expect(tester.state(editorView), same(editor));
    }
    expect(e.unsaved, isTrue);
    expect(fake.writes.length, writes, reason: 'no save on the way');
    await endEditor(tester, d);
  }, variant: onMacEngines);

  testWidgets('the source view copies its real tabs', (tester) async {
    viewport(tester, const Size(900, 600));
    await tester.pumpWidget(
      themed(readOnlyView(tabbed, path: 'main.go', wrap: false)),
    );
    await tester.pump();
    final copied = clipboardCopies(tester);
    final drag = await tester.startGesture(
      lineOf(tester, 'fmt.Println').topLeft + const Offset(1, 4),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await drag.moveTo(lineOf(tester, '\t}').topLeft + const Offset(0, 4));
    await tester.pump();
    await drag.up();
    await tester.pump();
    await _copy(tester);
    expect(copied.last, contains('\t\tfmt.Println(p.label)\t// said once\n'));
  }, variant: macCodeViews);

  for (final wrap in [true, false]) {
    testWidgets('the source view selects a tab a line high, wrap $wrap', (
      tester,
    ) async {
      viewport(tester, const Size(900, 600));
      await tester.pumpWidget(
        themed(readOnlyView(tabbed, path: 'main.go', wrap: wrap)),
      );
      await tester.pump();
      final drag = await tester.startGesture(
        lineOf(tester, '\tlabel').topLeft + const Offset(1, 4),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await drag.moveTo(lineOf(tester, '\t}').topLeft + const Offset(30, 4));
      await tester.pump();
      await drag.up();
      await tester.pump();
      final sumi = codeTextReadOnly ? 'sumi_' : '';
      await render(tester, shownView, 'tab_selection_$sumi$wrap');
      if (codeTextReadOnly) {
        // The code view paints a row-high box per row (the package's
        // selection_test, B-SEL-1); here, the lines it holds.
        final c = shownController(tester);
        final r = c.selection.primary.range;
        expect(c.document.lineAt(r.start), 7);
        expect(c.document.lineAt(r.end), 14);
        return;
      }
      // What the selection paints stays in its lines, a line high,
      // however large a tab's run is set; the text paints none of its own.
      final line = _sourceLine(tester, 'package').size.height;
      final color = DefaultSelectionStyle.of(
        tester.element(find.textContaining('\tlabel', findRichText: true)),
      ).selectionColor;
      final painted = <Rect>[];
      expect(
        tester.renderObject(find.byType(SourceView)),
        paints..everything((method, args) {
          if (method == #drawRect &&
              (args[1] as Paint).color.toARGB32() == color!.toARGB32()) {
            painted.add(args[0] as Rect);
          }
          return true;
        }),
      );
      // From '\tlabel' (line 9) to '\t}' (line 16), one rect a line.
      expect(painted.length, greaterThanOrEqualTo(8));
      for (final r in painted) {
        expect(r.height, closeTo(line, 0.01), reason: '$r');
      }
    }, variant: macCodeViews);
  }

  testWidgets('the editor: the caret after a tab, a click past one, a copy '
      'and a save keep the real tabs', (tester) async {
    final (d, fake) = await openEditor(tester, {
      'main.go': utf8.encode(tabbed),
    });
    final e = editOf(d);
    if (onNewEngine) {
      // A click lands where it's drawn: each tab's near half before it,
      // its far half after it, the f after both; the tab after the call
      // to its stop at 32.
      for (final (columns, offset) in [
        (1.0, 0),
        (2.5, 1),
        (5.0, 1),
        (6.5, 2),
        (8.2, 2),
        (8.8, 3),
        (29.0, 22),
        (31.0, 23),
        (32.2, 23),
      ]) {
        expect(
          await _editorClicked(tester, 13, columns),
          offset,
          reason: 'a click $columns columns in',
        );
      }
    } else {
      final context = tester.element(find.byType(SourceEditor));
      final column = columnWidth(_code(context), TextScaler.noScaling);
      final line = _editorLine(tester, 13);
      double x(int offset) =>
          line.getOffset(TextPosition(offset: offset))!.dx / column;
      expect(x(1), closeTo(4, 0.01));
      expect(x(2), closeTo(8, 0.01));
      expect(x(23), closeTo(32, 0.01));
      // A click lands where it's drawn: each tab's near half before it,
      // its far half after it, the f after both.
      final gutter = find.byType(DefaultCodeLineNumber);
      for (final (columns, offset) in [
        (1.0, 0),
        (2.5, 1),
        (5.0, 1),
        (6.5, 2),
        (8.2, 2),
        (8.8, 3),
      ]) {
        await tester.tapAt(
          // The text area starts after the change marks' column.
          Offset(
                tester.getTopRight(gutter).dx + markGap + markBar,
                tester.getTopLeft(gutter).dy,
              ) +
              line.offset +
              Offset(columns * column, line.preferredLineHeight / 2),
        );
        await tester.pump();
        // re_editor tells a double click by the real clock.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 350)),
        );
        final at = e.controller.selection;
        expect(at.isCollapsed, isTrue);
        expect(
          (at.extentIndex, at.extentOffset),
          (13, offset),
          reason: 'a click $columns columns in',
        );
      }
    }
    // Lines 13 and 14 copied as they are.
    final copied = clipboardCopies(tester);
    placeCaret(e, 13, 0, toLine: 14, toColumn: 2);
    await tester.pump();
    await _copy(tester);
    expect(copied.last, '\t\tfmt.Println(p.label)\t// said once\n\t}');
    // An edit and ⌘S: the bytes with their tabs.
    placeCaret(e, 11, 1);
    // Return carries the line's tab on sumi's engine; re_editor's typeIn
    // puts the text in as it is.
    await typeIn(tester, e, onNewEngine ? 'q := 0\n' : 'q := 0\n\t');
    await press(tester, LogicalKeyboardKey.keyS, cmd: true);
    expect(
      utf8.decode(fake.writes.single.data),
      tabbed.replaceFirst('\tp :=', '\tq := 0\n\tp :='),
    );
    await endEditor(tester, d);
  }, variant: onMacEngines);
}
