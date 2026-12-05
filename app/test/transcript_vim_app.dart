import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/native/native.dart';
import 'package:nushi/native/window_drag_linux.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/text/clock.dart';
import 'package:nushi/transcript/selection_lines.dart';
import 'package:nushi/transcript/transcript_selection.dart';
import 'package:nushi/transcript/vim/transcript_cursor.dart';
import 'package:nushi/transcript/vim/transcript_text.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';

import 'fake_daemon.dart';
import 'harness.dart';

/// An agent's answer with two paragraphs, a list and a code block.
const vimAnswer =
    'The cache is warm. Tests pass.\n\n'
    'A second paragraph here.\n\n'
    '- first item\n'
    '- second item\n\n'
    '```\n'
    'alpha = 1\n'
    'retries = 3\n'
    'omega = 9\n'
    '```';

/// A question and [vimAnswer] to it.
final List<Item> vimItems = [
  userSays('u', 'How warm is the cache?'),
  agentSays('a', vimAnswer),
];

/// The app on chat c of [items], the Vim keys setting [on], its turn
/// running when [busy], waiting on the user when [waiting] (a question
/// among [items]), its agent able to fork side chats with [fork] and to
/// rewind with [rewind],
/// the [files] named there in its folder (their names are links), in
/// [brightness]'s theme, settled; Linux's window and conventions on
/// Linux.
Future<(Daemon, FakeDaemon)> vimApp(
  WidgetTester tester, {
  List<Item>? items,
  Size size = const Size(1400, 900),
  bool on = true,
  bool busy = false,
  bool waiting = false,
  bool fork = false,
  bool rewind = false,
  List<String> files = const [],
  Brightness? brightness,
}) async {
  if (defaultTargetPlatform == TargetPlatform.linux) {
    native
      ..window = const LinuxWindow()
      ..conventions = linuxConventions;
  }
  vimKeys.value = on;
  showDetails.value = false;
  final status = ChatStatus(
    busy: busy,
    waiting: waiting,
    canFork: fork,
    canRewind: rewind,
    started: busy ? Int64(clock().millisecondsSinceEpoch) : null,
  );
  final c = chat('c', 'claude', 'A chat about a cache', status: status);
  final fake = FakeDaemon([c])
    ..answer = (input) => switch (input) {
      GetChatRequest(chatId: 'c') => GetChatResponse(
        chat: c,
        items: items ?? vimItems,
        status: status,
      ),
      FindChatFilesRequest() => FindChatFilesResponse(found: files),
      _ => null,
    };
  final d = await openApp(tester, fake, size: size, brightness: brightness);
  if (busy) {
    fake.emit(EventsResponse(chatId: 'c', seq: Int64(9), status: status));
    await tester.pump();
  }
  return (d, fake);
}

/// Chat c's Vim keys.
TranscriptVim vimOf(Daemon d) => TranscriptVim.of(d.chats['c']!)!;

/// The message box's focus.
FocusNode vimBox(WidgetTester tester) => tester
    .widget<EditableText>(
      find.descendant(
        of: find.byType(Composer),
        matching: find.byType(EditableText),
      ),
    )
    .focusNode;

/// How many times [fake] was asked to stop a turn.
int vimStops(FakeDaemon fake) =>
    fake.calls.whereType<CancelTurnRequest>().length;

/// [keys] typed one at a time, as a US keyboard sends them: each with
/// its character, Shift held for a capital and a shifted symbol.
Future<void> vimType(WidgetTester tester, String keys) async {
  for (final c in keys.split('')) {
    final (key, shift) = switch (c) {
      r'$' => (LogicalKeyboardKey.digit4, true),
      '^' => (LogicalKeyboardKey.digit6, true),
      '*' => (LogicalKeyboardKey.digit8, true),
      '(' => (LogicalKeyboardKey.digit9, true),
      ')' => (LogicalKeyboardKey.digit0, true),
      '{' => (LogicalKeyboardKey.bracketLeft, true),
      '}' => (LogicalKeyboardKey.bracketRight, true),
      '"' => (LogicalKeyboardKey.quote, true),
      '<' => (LogicalKeyboardKey.comma, true),
      '>' => (LogicalKeyboardKey.period, true),
      '[' => (LogicalKeyboardKey.bracketLeft, false),
      ']' => (LogicalKeyboardKey.bracketRight, false),
      "'" => (LogicalKeyboardKey.quote, false),
      ',' => (LogicalKeyboardKey.comma, false),
      '.' => (LogicalKeyboardKey.period, false),
      ';' => (LogicalKeyboardKey.semicolon, false),
      ' ' => (LogicalKeyboardKey.space, false),
      _ when RegExp('[0-9]').hasMatch(c) => (
        LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + int.parse(c)),
        false,
      ),
      _ => (
        LogicalKeyboardKey(c.toLowerCase().codeUnitAt(0)),
        c != c.toLowerCase(),
      ),
    };
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key, character: c);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
  }
}

/// Esc, then a frame.
Future<void> vimEsc(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pump();
}

/// The transcript's text as the cursor reads it in entry [key] (the
/// outermost with the key: a run's first call has it too).
String vimText(WidgetTester tester, String key) => EntryText.read(
  tester.renderObject(
    find
        .descendant(
          of: find.byType(TranscriptSelection),
          matching: find.byKey(ValueKey(key)),
        )
        .first,
  ),
  () {},
).flat.text;

/// The text from [c] on, in its entry.
String vimFrom(WidgetTester tester, TranscriptCursor c) =>
    vimText(tester, c.entry).substring(c.offset);

/// What the transcript's selection holds, with its lines.
String vimSelected(WidgetTester tester) => selectionLines(
  tester.renderObject(
    find
        .descendant(
          of: find.byType(TranscriptSelection),
          matching: find.byType(SelectableRegion),
        )
        .first,
  ),
);

/// Just inside [text]'s first character on screen, at its left; with
/// [end], just inside its last character, at its right.
Offset vimAt(WidgetTester tester, String text, {bool end = false}) {
  final p = tester.renderObject<RenderParagraph>(
    find.textContaining(text, findRichText: true).last,
  );
  final i = p.text.toPlainText().indexOf(text);
  final box = p
      .getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + text.length),
      )
      .first
      .toRect();
  return p.localToGlobal(
    end
        ? box.centerRight - const Offset(1, 0)
        : box.centerLeft + const Offset(1, 0),
  );
}
