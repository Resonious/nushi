import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/transcript_vim.dart';
import 'package:nushi/transcript_vim_edges.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_app.dart';

// The transcript's Vim keys by the view, through real key events: ⌃F ⌃B
// on the Mac, and PageDown PageUp everywhere.

/// A question and an answer of 80 one-line paragraphs, "Line 1 of the
/// answer." on.
final List<Item> _items = [
  userSays('u', 'Can you list them all?'),
  agentSays(
    'a',
    [for (var i = 1; i <= 80; i++) 'Line $i of the answer.'].join('\n\n'),
  ),
];

/// The app on [_items] at its bottom, with the mode entered.
Future<(Daemon, TranscriptVim)> _normal(WidgetTester tester) async {
  final (d, _) = await vimApp(tester, items: _items);
  await tester.tap(
    find.textContaining('Line 70 of', findRichText: true),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await vimEsc(tester);
  final vim = vimOf(d);
  expect(vim.mode, VimMode.normal);
  return (d, vim);
}

/// The number of the line the cursor is on; 0 on the question.
int _line(WidgetTester tester, TranscriptVim vim) {
  final c = vim.cursor!;
  if (c.entry == 'u') return 0;
  final text = vimText(tester, c.entry);
  final from = text.lastIndexOf('\n', c.offset) + 1;
  final m = RegExp(r'^Line (\d+) of').firstMatch(text.substring(from));
  return int.parse(m![1]!);
}

/// What the transcript shows through.
Rect _view(TranscriptVim vim) => viewOf(vim.layout()!.column);

/// Where the transcript is scrolled to.
double _offset(TranscriptVim vim) => vim.follower.scroll.position.pixels;

void main() {
  setUpAll(loadFonts);

  testWidgets('⌃F and ⌃B on the Mac and PageDown and PageUp move a view '
      'less two lines, the cursor with it; a count goes as many', (
    tester,
  ) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'gg');
    final top = _offset(vim);
    final height = _view(vim).height;

    await press(tester, LogicalKeyboardKey.keyF, ctrl: true, settle: false);
    await tester.pump();
    final page = _offset(vim) - top;
    expect(page, greaterThan(height * .8));
    expect(page, lessThan(height));
    expect(_line(tester, vim), greaterThan(10));
    expect(d.chats['c']!.find.query, isNull, reason: 'not Find');

    await press(tester, LogicalKeyboardKey.keyB, ctrl: true, settle: false);
    await tester.pump();
    expect(_offset(vim), top);

    await press(tester, LogicalKeyboardKey.pageDown, settle: false);
    await tester.pump();
    expect(_offset(vim) - top, page);
    await press(tester, LogicalKeyboardKey.pageUp, settle: false);
    await tester.pump();
    expect(_offset(vim), top);

    await vimType(tester, '2');
    await press(tester, LogicalKeyboardKey.keyF, ctrl: true, settle: false);
    await tester.pump();
    expect(_offset(vim) - top, greaterThan(1.8 * page));
    expect(vim.mode, VimMode.normal);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('where Control is the command key PageDown and PageUp page, '
      'Ctrl+B keeps its meaning and Ctrl+F is Find', (tester) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'gg');
    final top = _offset(vim);
    final at = vim.cursor;

    await press(tester, LogicalKeyboardKey.pageDown, settle: false);
    await tester.pump();
    expect(_offset(vim), greaterThan(top));
    expect(_line(tester, vim), greaterThan(10));
    await press(tester, LogicalKeyboardKey.pageUp, settle: false);
    await tester.pump();
    expect(_offset(vim), top);

    final was = vim.cursor;
    await press(tester, LogicalKeyboardKey.keyB, ctrl: true, settle: false);
    await tester.pump();
    expect(vim.cursor, was);
    expect(_offset(vim), top);
    expect(vim.hint, VimHint.write, reason: 'a key the mode has no use for');
    expect(at, isNotNull);

    await press(tester, LogicalKeyboardKey.keyF, ctrl: true, settle: false);
    await tester.pump();
    expect(d.chats['c']!.find.query, isNotNull);
    expect(d.chats['c']!.find.focus.hasFocus, isTrue);
    expect(vim.mode, VimMode.off);
    await closeView(tester, d);
  }, variant: onLinux);
}
