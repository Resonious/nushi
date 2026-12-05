import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/indent_guides.dart';
import 'package:nushi/editor/source_spans.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/settings/settings.dart';

import 'file_edit_helpers.dart';
import 'harness.dart';
import 'shown_source.dart';

// Scroll past end (the Files pane's ⋯, Claude desktop's): a source scrolls
// on until its last line is at the top.

/// 80 lines: more than any view here shows.
final String _long = [for (var i = 1; i <= 80; i++) 'line $i'].join('\n');

const _pad = EdgeInsets.fromLTRB(28, 22, 28, 28);

/// The vertical scroll of the view below [of].
ScrollPosition _down(WidgetTester tester, Finder of) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: of,
            matching: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            ),
          )
          .first,
    )
    .position;

/// Scrolls the editor to its end; then where its last line is: its top
/// from the editor's top, or with [bottom] its foot from the editor's
/// foot, where re_editor laid it out (as the indent guides read it) or
/// the code view's row.
Future<double> _lastLine(WidgetTester tester, {bool bottom = false}) async {
  final p = _down(tester, editorView);
  p.jumpTo(p.maxScrollExtent);
  await tester.pump();
  final editor = tester.getRect(editorView);
  if (onNewEngine) {
    final line = sumiController(tester).globalRectOfLines(79, 79)!;
    return bottom ? editor.bottom - line.bottom : line.top - editor.top;
  }
  final overlay = tester.widget<IndentGuideOverlay>(
    find.byType(IndentGuideOverlay),
  );
  final gutter =
      overlay.gutter.currentContext!.findRenderObject()! as RenderBox;
  final line = overlay.lines.value!.paragraphs.firstWhere((l) => l.index == 79);
  final top = gutter.localToGlobal(Offset.zero).dy + line.offset.dy;
  return bottom ? editor.bottom - (top + line.height) : top - editor.top;
}

void main() {
  test('the room under the last line puts it at the top, never less than '
      'the inset', () {
    expect(pastEndPadding(600, 18, top: 28, bottom: 28), 554);
    expect(pastEndPadding(10, 18, top: 28, bottom: 28), 28);
  });

  for (final wrap in [true, false]) {
    testWidgets('the source view: off, its end is the last line; on, the '
        'last line scrolls to the top, wrap $wrap', (tester) async {
      viewport(tester, const Size(600, 400));
      Future<Rect> end({required bool on}) async {
        await tester.pumpWidget(
          themed(
            readOnlyView(
              _long,
              path: 'a.txt',
              wrap: wrap,
              padding: _pad,
              pastEnd: on,
            ),
          ),
        );
        await tester.pump();
        final p = _down(tester, shownView);
        p.jumpTo(p.maxScrollExtent);
        await tester.pump();
        return lineOf(tester, 'line 80');
      }

      final off = await end(on: false);
      final view = tester.getRect(shownView);
      expect(off.bottom, closeTo(view.bottom - _pad.bottom, 1));
      final on = await end(on: true);
      expect(on.top, closeTo(view.top + _pad.top, 1));
      await render(
        tester,
        shownView,
        'scroll_past_end_${codeTextReadOnly ? 'sumi_' : ''}$wrap',
      );
    }, variant: codeViews);
  }

  testWidgets('the editor scrolls on as far, and as the window grows', (
    tester,
  ) async {
    final (d, _) = await openEditor(
      tester,
      {'a.txt': utf8.encode(_long)},
      open: const ['a.txt'],
    );
    double most() => _down(tester, editorView).maxScrollExtent;
    final off = most();
    // Scrolled to its end: off, the last line's foot at the bottom inset;
    // on, its top at the top inset, the view's 22 (file_view.dart).
    expect(await _lastLine(tester, bottom: true), closeTo(28, 1));
    scrollPastEnd.value = true;
    await tester.pumpAndSettle();
    expect(most(), greaterThan(off));
    expect(await _lastLine(tester), closeTo(22, 1));
    // A taller view: the room follows its height, so the last line still
    // comes to the top.
    viewport(tester, const Size(1700, 1000));
    await tester.pumpAndSettle();
    expect(await _lastLine(tester), closeTo(22, 1));
    await endEditor(tester, d);
  }, variant: onMacEngines);
}
