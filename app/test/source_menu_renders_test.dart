import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/source_view.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/main.dart';

import 'fake_daemon.dart' show loadFonts;
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'shown_source.dart';

// The right-click menu in a file's source in the Files pane (issue 75),
// looked at full size: over the editor with lines selected (in each
// engine), and over a read-only source, at both widths in both themes.

/// Lines ending both in CRLF and LF; a file that can't be written, so
/// shown read-only.
final List<int> _mixed = utf8.encode('package main\r\n\nfunc main() {\n}\n');

/// The spans the source views show: more once highlighted.
int _spans(WidgetTester tester) {
  var n = 0;
  final texts = find.descendant(
    of: find.byType(SourceView),
    matching: find.byType(RichText),
  );
  for (final r in tester.widgetList<RichText>(texts)) {
    r.text.visitChildren((_) {
      n++;
      return true;
    });
  }
  return n;
}

void main() {
  setUpAll(loadFonts);

  for (final brightness in renderThemes) {
    final theme = brightness.name;
    for (final width in [1700.0, 720.0]) {
      final w = width.toInt();
      testWidgets('renders: the menu in the editor, $w, $theme', (
        tester,
      ) async {
        final (d, _) = await openEditor(
          tester,
          {'main.go': utf8.encode(tabbed)},
          width: width,
          brightness: brightness,
        );
        placeCaret(editOf(d), 5, 0, toLine: 7, toColumn: 6);
        await tester.pumpAndSettle();
        final editor = tester.getRect(editorText);
        await tester.tapAt(
          Offset(editor.left + 160, editor.top + 140),
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(find.text('Copy'), findsOneWidget);
        final engine = onNewEngine ? '_sumi' : '';
        await render(
          tester,
          find.byType(NushiApp),
          'menu75_${w}_editor${engine}_$theme',
        );
        await endEditor(tester, d);
      }, variant: onMacEngines);

      testWidgets('renders: the menu in a read-only source, $w, $theme', (
        tester,
      ) async {
        final (d, _) = await openEditor(
          tester,
          {'main.go': utf8.encode(tabbed), 'mixed.go': _mixed},
          width: width,
          brightness: brightness,
          readOnly: const {'mixed.go'},
        );
        final app = find.byType(NushiApp);
        final plain = codeTextReadOnly ? 0 : _spans(tester);
        chatC(d).openInFiles('mixed.go');
        await tester.pumpAndSettle();
        if (codeTextReadOnly) {
          await settleSpans(tester);
          // Its first three lines selected, and a right-click in them.
          final col = codeColumn(tester);
          final drag = await tester.startGesture(
            pointAt(tester, 'package main', dx: 2 * col),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          await drag.moveTo(pointAt(tester, 'func main', dx: 6 * col));
          await tester.pump();
          await drag.up();
          await tester.pumpAndSettle();
          await tester.tapAt(
            pointAt(tester, 'func main', dx: 3 * col),
            buttons: kSecondaryButton,
            kind: PointerDeviceKind.mouse,
          );
          await tester.pumpAndSettle();
          await render(tester, app, 'menu75_${w}_source_sumi_$theme');
          await endEditor(tester, d);
          return;
        }
        // Its highlighting lands first: a selection made before it is
        // cleared as the lines' text changes (issue 100).
        await untilReal(
          tester,
          () => _spans(tester) > plain,
          limit: const Duration(seconds: 5),
        );
        await tester.pump();
        final view = tester.getRect(find.byType(SourceView));
        // Its first three lines selected.
        final drag = await tester.startGesture(
          Offset(view.left + 60, view.top + 12),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await drag.moveTo(Offset(view.left + 140, view.top + 48));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
        await tester.tapAt(
          Offset(view.left + 120, view.top + 50),
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        await render(tester, app, 'menu75_${w}_source_$theme');
        await endEditor(tester, d);
      }, variant: macCodeViews);
    }
  }
}
