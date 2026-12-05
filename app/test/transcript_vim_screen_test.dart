import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';
import 'package:nushi/transcript/vim/transcript_vim_edges.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_app.dart';

// The transcript's Vim keys by the view, through real key events: H M L,
// zz zt zb, ⌃F ⌃B on the Mac, and PageDown PageUp everywhere.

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

/// Line [i]'s box on screen.
Rect _box(WidgetTester tester, int i) =>
    tester.getRect(find.textContaining('Line $i of', findRichText: true).last);

/// What the transcript shows through.
Rect _view(TranscriptVim vim) => viewOf(vim.layout()!.column);

/// Whether line [i] is wholly in view.
bool _whole(WidgetTester tester, TranscriptVim vim, int i) {
  final view = _view(vim);
  final box = _box(tester, i);
  return box.top >= view.top - .5 && box.bottom <= view.bottom + .5;
}

/// Where the transcript is scrolled to.
double _offset(TranscriptVim vim) => vim.follower.scroll.position.pixels;

void main() {
  setUpAll(loadFonts);

  testWidgets('H and L go to the top and bottom lines in view, three lines '
      'in where the view goes on; a count the count-th line, but never '
      'nearer the edge than that, as Vim; M to the middle; the view stays', (
    tester,
  ) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, '30k');
    final offset = _offset(vim);

    await vimType(tester, 'H');
    final top = _line(tester, vim);
    expect(_offset(vim), offset);
    expect(_whole(tester, vim, top - 3), isTrue);
    expect(_whole(tester, vim, top - 4), isFalse);
    await vimType(tester, '2H');
    expect(_line(tester, vim), top, reason: 'inside the room, as H');
    await vimType(tester, '5H');
    expect(_line(tester, vim), top + 1);

    await vimType(tester, 'L');
    final bottom = _line(tester, vim);
    expect(_offset(vim), offset);
    expect(_whole(tester, vim, bottom + 3), isTrue);
    expect(_whole(tester, vim, bottom + 4), isFalse);
    await vimType(tester, '3L');
    expect(_line(tester, vim), bottom, reason: 'inside the room, as L');
    await vimType(tester, '6L');
    expect(_line(tester, vim), bottom - 2);

    await vimType(tester, 'M');
    final middle = _line(tester, vim);
    expect(_offset(vim), offset);
    expect(
      (_box(tester, middle).center.dy - _view(vim).center.dy).abs(),
      lessThan(_box(tester, middle).height * 2),
    );
    expect(vim.hint, isNull, reason: 'no flash where it stayed, as Vim');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("H at the transcript's top and L at its bottom go to its first "
      'and last lines', (tester) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'gg');
    await vimType(tester, 'jH');
    expect(_line(tester, vim), 0);
    await vimType(tester, 'GkL');
    expect(_line(tester, vim), 80);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('zt, zb and zz scroll the cursor’s line to the top, bottom '
      'and middle of the view, zt and zb three lines in as Vim’s scrolloff, '
      'so the next j or k doesn’t scroll; the follower held, the cursor '
      'staying; one that can’t scroll stays without a flash', (tester) async {
    final (d, vim) = await _normal(tester);
    // Off the view's top, where the motion left it.
    await vimType(tester, '30k10j');
    final at = vim.cursor;
    final line = _line(tester, vim);
    final room = revealRoom * _box(tester, line).height;

    await vimType(tester, 'zt');
    expect((_box(tester, line).top - _view(vim).top - room).abs(), lessThan(1));
    expect(vim.follower.following, isFalse);
    final top = _offset(vim);
    await vimType(tester, 'jk');
    expect(_offset(vim), top, reason: 'room kept, no jerk');
    await vimType(tester, 'zb');
    expect(
      (_view(vim).bottom - _box(tester, line).bottom - room).abs(),
      lessThan(1),
    );
    final bottom = _offset(vim);
    await vimType(tester, 'kj');
    expect(_offset(vim), bottom, reason: 'room kept, no jerk');
    await vimType(tester, 'zz');
    expect(
      (_box(tester, line).center.dy - _view(vim).center.dy).abs(),
      lessThan(1),
    );
    expect(vim.cursor, at);
    expect(vim.hint, isNull);
    expect(vim.pending, '');

    await vimType(tester, 'gg');
    final first = _offset(vim);
    await vimType(tester, 'zb');
    expect(_offset(vim), first, reason: 'the first line can’t go down');
    expect(vim.hint, isNull, reason: 'no flash, as Vim');
    await closeView(tester, d);
  }, variant: onMac);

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
    expect(vim.hint, VimHint.nothing, reason: 'a key the mode has no use for');
    expect(at, isNotNull);

    await press(tester, LogicalKeyboardKey.keyF, ctrl: true, settle: false);
    await tester.pump();
    expect(d.chats['c']!.find.query, isNotNull);
    expect(d.chats['c']!.find.focus.hasFocus, isTrue);
    expect(vim.mode, VimMode.off);
    await closeView(tester, d);
  }, variant: onLinux);
}
