import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/flutter_ui.dart';

import 'harness.dart';
import 'shown_source.dart';

// A read-only file's view on the desktop: sumi's code view, and
// `SourceView`, which a rollback brings back and the phone keeps
// (spec C.4.6): highlighting, long lines, copying and selections.

/// The spans `SourceView` shows: more once it is highlighted.
int _spans(WidgetTester tester) {
  var n = 0;
  for (final r in tester.widgetList<RichText>(find.byType(RichText))) {
    r.text.visitChildren((_) {
      n++;
      return true;
    });
  }
  return n;
}

Widget _host(String text) => themed(readOnlyView(text, path: 'a.dart'));

Future<void> _selectAllCopy(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  await tester.pump();
}

void main() {
  const code = 'void main() {\n  final x = 1;\n  print("hi \$x");\n}\n';

  testWidgets('a rebuild with the same text while it highlights keeps the '
      'highlighting', (tester) async {
    await tester.pumpWidget(_host(code));
    if (codeTextReadOnly) {
      // An equal text is no change: nothing read again, the spans asked
      // for go on and land.
      final c = shownController(tester);
      final version = c.version;
      await tester.pumpWidget(_host(String.fromCharCodes(code.codeUnits)));
      expect(shownController(tester), same(c));
      expect(c.version, version);
      await settleSpans(tester);
      return;
    }
    final plain = _spans(tester);
    // PreviewBody decodes the file again on each build: an equal string,
    // not the same one.
    await tester.pumpWidget(_host(String.fromCharCodes(code.codeUnits)));
    await untilReal(
      tester,
      () => _spans(tester) > plain,
      limit: const Duration(seconds: 5),
    );
  }, variant: codeViews);

  testWidgets('wrap off, a long line has room for all of it', (tester) async {
    viewport(tester, const Size(600, 400));
    final long = 'x' * 1000;
    await tester.pumpWidget(
      themed(readOnlyView('$long\nshort\n', path: 'a.txt', wrap: false)),
    );
    if (codeTextReadOnly) {
      // Scrolled all the way, its end shows inside the view.
      final across = shownAcross(tester);
      final start = lineOf(tester, 'xxxx').left;
      final end = start + 1000 * codeColumn(tester);
      across.jumpTo(across.maxScrollExtent);
      await tester.pump();
      expect(end - across.pixels, lessThanOrEqualTo(600));
      return;
    }
    final line = tester.renderObject<RenderParagraph>(
      find.textContaining('xxxx', findRichText: true).first,
    );
    // Nothing of its end is clipped where the view scrolls to.
    expect(
      line.getMaxIntrinsicWidth(double.infinity),
      lessThanOrEqualTo(line.size.width),
    );
  }, variant: codeViews);

  for (final wrap in [true, false]) {
    testWidgets('⌘A ⌘C copies the whole file, not the lines in sight, '
        'wrap $wrap', (tester) async {
      viewport(tester, const Size(800, 600));
      final text =
          '${[for (var i = 1; i <= 2000; i++) 'line $i'].join('\n')}\n';
      await tester.pumpWidget(
        themed(readOnlyView(text, path: 'a.txt', wrap: wrap)),
      );
      await tester.pump();
      final copied = clipboardCopies(tester);
      await tapSource(tester, 'line 3');
      await tester.pump();
      await _selectAllCopy(tester);
      expect(copied.last, text);
      // A selection made after it copies only what it holds: in the code
      // view a click leaves none, and ⌘C copies nothing. (Its ⌘A shows
      // the caret at the end, as every command reveals it, spec A.13.1.)
      if (codeTextReadOnly) {
        await tester.tap(shownView, kind: PointerDeviceKind.mouse);
      } else {
        await tapSource(tester, 'line 3');
      }
      await tester.pump();
      final copies = copied.length;
      await press(tester, LogicalKeyboardKey.keyC, cmd: true, settle: false);
      if (codeTextReadOnly) {
        expect(shownController(tester).selection.primary.isEmpty, isTrue);
        expect(copied.length, copies);
      } else {
        expect(copied.last, isNot(text));
      }
    }, variant: macCodeViews);
  }

  testWidgets('a line cut short copies its own text, not the note', (
    tester,
  ) async {
    viewport(tester, const Size(800, 600));
    final long = '${'a' * 5100}END';
    await tester.pumpWidget(
      themed(readOnlyView('$long\nb\n', path: 'min.js', wrap: false)),
    );
    await tester.pump();
    // The code view cuts nothing: no note (spec B-D5).
    expect(
      find.textContaining('(103 more)', findRichText: true),
      codeTextReadOnly ? findsNothing : findsOne,
    );
    final copied = clipboardCopies(tester);
    // From the long line's start to the next one's: all of it selected.
    final Offset from;
    final Offset to;
    if (codeTextReadOnly) {
      from = pointAt(tester, 'aaaa', dx: 1);
      to = pointAt(tester, 'b', dx: 1);
    } else {
      from =
          tester.getTopLeft(find.textContaining('aaaa', findRichText: true)) +
          const Offset(1, 4);
      to =
          tester.getTopLeft(find.text('b', findRichText: true).first) +
          const Offset(0, 4);
    }
    final drag = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await drag.moveTo(to);
    await tester.pump();
    await drag.up();
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyC, cmd: true, settle: false);
    expect(copied.last, '$long\n');
  }, variant: macCodeViews);

  // Issue 100: a line's text laid out anew (the highlighting landing, the
  // file read again) dropped its selection under containers that still
  // pointed at it, and the next full repaint threw in Flutter's
  // selection code. The code view keeps the selection through both (a
  // re-read maps it, spec C.4.5).
  for (final wrap in [true, false]) {
    for (final (from, to, change) in [
      ('void', 'void', 'highlight'),
      ('void', 'print', 'highlight'),
      ('print', 'void', 'highlight'),
      ('void', 'print', 'read'),
    ]) {
      testWidgets('a selection from "$from" to "$to" when the $change '
          'lands, then a full repaint, wrap $wrap', (tester) async {
        viewport(tester, const Size(800, 600));
        await tester.pumpWidget(
          themed(readOnlyView(code, path: 'a.dart', wrap: wrap)),
        );
        // A line's selectable joins its list's a frame later.
        await tester.pump();
        final plain = codeTextReadOnly ? 0 : _spans(tester);
        Offset at(String word, double dx) => codeTextReadOnly
            ? pointAt(tester, word, dx: dx)
            : tester.getTopLeft(
                    find.textContaining(word, findRichText: true).first,
                  ) +
                  Offset(dx, 6);
        final drag = await tester.startGesture(
          at(from, 2),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await drag.moveTo(at(to, 60));
        await tester.pump();
        await drag.up();
        await tester.pump();
        final copied = clipboardCopies(tester);
        await press(tester, LogicalKeyboardKey.keyC, cmd: true, settle: false);
        expect(copied.last, isNotEmpty, reason: 'something was selected');
        if (change == 'read') {
          await tester.pumpWidget(
            themed(readOnlyView('$code// more\n', path: 'a.dart', wrap: wrap)),
          );
        } else if (codeTextReadOnly) {
          await settleSpans(tester);
        } else {
          expect(_spans(tester), plain, reason: 'not highlighted yet');
          await untilReal(
            tester,
            () => _spans(tester) > plain,
            limit: const Duration(seconds: 5),
          );
          await tester.pump();
        }
        void again(RenderObject o) {
          o
            ..markNeedsPaint()
            ..visitChildren(again);
        }

        tester.binding.renderViews.forEach(again);
        await tester.pump();
        expect(tester.takeException(), isNull);
        await press(tester, LogicalKeyboardKey.keyC, cmd: true, settle: false);
        if (codeTextReadOnly) {
          // What it held is still held, and copies the same.
          expect(copied, hasLength(2));
          expect(copied.last, copied.first);
        } else {
          // What it held is gone from sight, and from a copy.
          expect(copied.length, 1);
        }
      }, variant: macCodeViews);
    }
  }
}
