import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/files/files_pane.dart' show FilesPane;
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/main.dart' show NushiApp;
import 'package:sumi/sumi.dart' show CodeText;

import 'fake_daemon.dart' show FakeDaemon, loadFonts;
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'shown_source.dart';

// Reply in a file's source in the Files pane, as in the transcript: text
// selected with the mouse shows Reply over it, Reply opens the reply box,
// and what's written goes to the chat's box as a reply card quoting the
// text selected with its path and lines.

// Spaces, not tabs: the tests place the pointer by characters.
const _source =
    '"""The job queue."""\n'
    '\n'
    'def drain(jobs):\n'
    '    for job in range jobs:\n'
    '        job.run()\n'
    '\n'
    '    return len(jobs)\n';

/// The app on [path] holding [_source]; read-only with [readOnly].
Future<(Daemon, FakeDaemon)> _openWith(
  WidgetTester tester, {
  String path = 'drain.py',
  bool readOnly = true,
  double width = 1700,
  Brightness brightness = Brightness.dark,
}) async {
  final opened = await openEditor(
    tester,
    {path: utf8.encode(_source)},
    open: [path],
    readOnly: {if (readOnly) path},
    width: width,
    brightness: brightness,
  );
  await settleSpans(tester);
  return opened;
}

/// [_openWith]'s app, read-only.
Future<Daemon> _open(WidgetTester tester) async => (await _openWith(tester)).$1;

/// A drag with the mouse from [from] to [to].
Future<void> _drag(WidgetTester tester, Offset from, Offset to) async {
  final drag = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await tester.pump();
  await drag.moveTo(Offset.lerp(from, to, .5)!);
  await tester.pump();
  await drag.moveTo(to);
  await tester.pump();
  await drag.up();
  await tester.pumpAndSettle();
}

/// Selects `range jobs` on line 4 with the mouse.
Future<void> _select(WidgetTester tester) async {
  final col = codeColumn(tester);
  final at = pointAt(tester, 'range jobs');
  await _drag(
    tester,
    at + const Offset(1, 0),
    at + Offset('range jobs'.length * col - 1, 0),
  );
}

Finder get _toolbar => find.byType(SelectionToolbar);

Finder get _field => find.descendant(
  of: find.byType(ReplyBox),
  matching: find.byType(TextField),
);

List<Reply> _cards(Daemon d) => chatC(d).draft.replies.value;

void main() {
  setUpAll(loadFonts);

  testWidgets('selected text in a read-only file has Reply over it; the '
      'reply goes to the box as a card quoting the text selected with its '
      'path and line, the note its text, and the file stays', (tester) async {
    final d = await _open(tester);
    expect(_toolbar, findsNothing);
    await _select(tester);
    expect(shownController(tester).selectedText, 'range jobs');
    expect(_toolbar, findsOneWidget);
    expect(
      find.descendant(of: _toolbar, matching: find.text('Side chat')),
      findsNothing,
    );
    // Over the selection.
    final line = lineOf(tester, 'range jobs');
    expect(tester.getRect(_toolbar).bottom, lessThanOrEqualTo(line.top));
    await tester.tap(
      find.descendant(of: _toolbar, matching: find.text('Quote')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsOneWidget);
    expect(_toolbar, findsNothing);
    // The box quotes what was selected, as the transcript's does.
    expect(
      find.descendant(
        of: find.byType(ReplyBox),
        matching: find.text('range jobs'),
      ),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(_field).focusNode!.hasFocus, isTrue);
    await tester.enterText(_field, 'Could this run them in parallel?');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsNothing);
    expect(_cards(d), [
      (
        quote: '`drain.py`, line 4:\n```py\nrange jobs\n```',
        text: 'Could this run them in parallel?',
        from: '',
      ),
    ]);
    // Still in the file, its view focused again for the next one.
    expect(showsSource(tester, 'def drain'), isTrue);
    expect(
      CodeText.readOnlyAt(FocusManager.instance.primaryFocus!.context!),
      isTrue,
    );
    await endEditor(tester, d);
  }, variant: onMac);

  testWidgets('a selection over lines quotes them as selected, the first '
      'and last line numbered', (tester) async {
    final d = await _open(tester);
    final col = codeColumn(tester);
    await _drag(
      tester,
      pointAt(tester, 'def drain', dx: 4 * col + 1),
      pointAt(tester, 'job.run()', dx: 5 * col - 1),
    );
    await tester.tap(
      find.descendant(of: _toolbar, matching: find.text('Quote')),
    );
    await tester.pumpAndSettle();
    // The box shows the file's text as written, not as Markdown.
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: find.byType(QuoteBlock),
              matching: find.byType(Text),
            ),
          )
          .data,
      'drain(jobs):\n    for job in range jobs:\n        job.r',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      _cards(d).single.quote,
      '`drain.py`, lines 3–5:\n```py\n'
      'drain(jobs):\n    for job in range jobs:\n        job.r\n```',
    );
    expect(_cards(d).single.text, isEmpty);
    await endEditor(tester, d);
  }, variant: onMac);

  testWidgets('Escape closes the box, nothing added, the focus back in the '
      'file; a click with nothing selected shows nothing', (tester) async {
    final d = await _open(tester);
    await tester.tapAt(
      pointAt(tester, 'return len'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(_toolbar, findsNothing);
    expect(find.byType(ReplyBox), findsNothing);
    await _select(tester);
    await tester.tap(
      find.descendant(of: _toolbar, matching: find.text('Quote')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(_field, 'Never mind');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsNothing);
    expect(_toolbar, findsNothing);
    expect(_cards(d), isEmpty);
    expect(
      CodeText.readOnlyAt(FocusManager.instance.primaryFocus!.context!),
      isTrue,
    );
    // A click elsewhere takes the toolbar away.
    await _select(tester);
    expect(_toolbar, findsOneWidget);
    await tester.tapAt(
      pointAt(tester, 'return len'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(_toolbar, findsNothing);
    await endEditor(tester, d);
  }, variant: onMac);

  testWidgets('Q on a selection in a read-only file opens the box; with '
      'nothing selected it opens none', (tester) async {
    final d = await _open(tester);
    await tester.tapAt(
      pointAt(tester, 'return len'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsNothing);
    await _select(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsOneWidget);
    expect(tester.widget<TextField>(_field).controller!.text, isEmpty);
    await endEditor(tester, d);
  }, variant: onMac);

  testWidgets('in a file being edited: Reply over a selection works and '
      'saves nothing, but R is typed, never a reply', (tester) async {
    final (d, fake) = await _openWith(tester, readOnly: false);
    expect(sumiController(tester).readOnly, isFalse);
    // An edit not saved yet: the box leaves it so, as find does.
    final edit = editOf(d, 'drain.py');
    placeCaret(edit, 6, 20);
    await typeIn(tester, edit, ' + 0');
    await tester.pumpAndSettle();
    expect(edit.canSave, isTrue);
    await _select(tester);
    expect(_toolbar, findsOneWidget);
    await tester.tap(
      find.descendant(of: _toolbar, matching: find.text('Quote')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(_field, 'Why count them here?');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_cards(d).single.quote, contains('range jobs'));
    expect(_cards(d).single.text, 'Why count them here?');
    expect(fake.writes, isEmpty);
    // The editor has the focus back, its selection kept; R goes to it.
    expect(editorFocused, isTrue);
    expect(sumiController(tester).selectedText, 'range jobs');
    // Nothing takes the key, so the text input gets it: typed over the
    // selection.
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.keyR), isFalse);
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsNothing);
    await typeIn(tester, edit, 'r');
    await tester.pumpAndSettle();
    expect(find.byType(ReplyBox), findsNothing);
    expect(sumiController(tester).selectedText, isEmpty);
    expect(sumiController(tester).document.lineText(3), '    for job in r:');
    await endEditor(tester, d);
  }, variant: onMac);

  testWidgets('in an archived chat, or one whose session is gone, which '
      'have no box, a selection offers no Reply and R opens none, as in '
      'the transcript', (tester) async {
    final d = await _open(tester);
    final chat = chatC(d);
    for (final gone in [false, true]) {
      chat
        ..archived = !gone
        ..sessionGone = gone;
      await _select(tester);
      expect(shownController(tester).selectedText, 'range jobs');
      expect(_toolbar, findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
      await tester.pumpAndSettle();
      expect(find.byType(ReplyBox), findsNothing);
    }
    chat.sessionGone = false;
    await _select(tester);
    expect(_toolbar, findsOneWidget);
    expect(_cards(d), isEmpty);
    await endEditor(tester, d);
  }, variant: onMac);

  /// Selects, replies with [note] and sends it.
  Future<void> reply(WidgetTester tester, String note) async {
    await _select(tester);
    await tester.tap(
      find.descendant(of: _toolbar, matching: find.text('Quote')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(_field, note);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
  }

  testWidgets('from an expanded Files pane, which hides the box, a toast '
      'says where the card went; beside the chat none does', (tester) async {
    final d = await _open(tester);
    await reply(tester, 'Is this the only caller?');
    expect(find.text('Added to your message'), findsNothing);
    await tester.tap(
      find.descendant(
        of: find.byType(FilesPane),
        matching: find.byTooltip('Expand'),
      ),
    );
    await tester.pumpAndSettle();
    await reply(tester, 'Could it stop early?');
    expect(find.text('Added to your message'), findsOneWidget);
    expect(_cards(d), hasLength(2));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    // The same quote with no note again: the box keeps one, and says so.
    await reply(tester, '');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await reply(tester, '');
    expect(find.text('Already in your message'), findsOneWidget);
    expect(find.text('Added to your message'), findsNothing);
    expect(_cards(d), hasLength(3));
    await tester.pump(const Duration(seconds: 5));
    await endEditor(tester, d);
  }, variant: onMac);

  testWidgets('in a window so narrow the Files pane lies over the chat, a '
      'toast says where the card went', (tester) async {
    final (d, _) = await _openWith(tester, width: 720);
    await reply(tester, 'Is this the only caller?');
    expect(find.text('Added to your message'), findsOneWidget);
    expect(_cards(d).single.text, 'Is this the only caller?');
    await tester.pump(const Duration(seconds: 5));
    await endEditor(tester, d);
  }, variant: onMac);

  for (final brightness in renderThemes) {
    for (final width in [1700.0, 720.0]) {
      final name = '${width.toInt()}_${brightness.name}';
      renderTest('renders: Reply over a selection in a file, then its box, '
          '$name', (tester) async {
        final (d, _) = await _openWith(
          tester,
          width: width,
          brightness: brightness,
        );
        final app = find.byType(NushiApp);
        await _select(tester);
        await flushWork(tester);
        await render(tester, app, 'source_reply_${name}_toolbar');
        await tester.tap(
          find.descendant(of: _toolbar, matching: find.text('Quote')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(_field, 'Could this run them in parallel?');
        await tester.pumpAndSettle();
        await render(tester, app, 'source_reply_${name}_box');
        await endEditor(tester, d);
      }, variant: onMac);
    }
  }
}
