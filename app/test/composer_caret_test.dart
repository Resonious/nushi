import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/composer/clipboard_files.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart' show NushiApp;
import 'package:nushi/native/native.dart';
import 'package:nushi/settings/settings.dart' show showDetails;
import 'package:nushi/spelling/spell_check.dart';
import 'package:nushi/tasks/subagent_pane.dart';

import 'composer_fixture.dart';
import 'fake_daemon.dart';
import 'harness.dart';

// The box's caret stays in sight after every edit. A long paste filled the
// box to its height and ⇧⏎ started a line under its bottom edge, the caret
// on it hidden: a field brings its caret into view after what's typed or
// pasted, not after code sets its text (startLine, a completion, a message
// put back).

/// Lines of invented notes, [n] of them.
String _notes(int n) => [
  for (var i = 1; i <= n; i++) 'Note $i: water the ferns on the north window',
].join('\n');

/// The clipboard as a test has it: no files, no picture.
class _NoFiles implements ClipboardFiles {
  const new();

  @override
  Future<List<String>> files() async => const [];

  @override
  Future<Uint8List?> image() async => null;
}

/// ⌘V of [text] into the focused box, as the system's clipboard holds it.
Future<void> _paste(WidgetTester tester, String text) async {
  native.clipboard = const _NoFiles();
  final messenger = tester.binding.defaultBinaryMessenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return switch (call.method) {
        'Clipboard.getData' => {'text': text},
        'Clipboard.hasStrings' => {'value': true},
        _ => null,
      };
    });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  await press(tester, LogicalKeyboardKey.keyV, cmd: true);
}

Future<void> _shiftEnter(WidgetTester tester) =>
    press(tester, LogicalKeyboardKey.enter, shift: true);

/// Types [c] at the caret, as the system's text input does.
Future<void> _type(WidgetTester tester, EditableTextState e, String c) async {
  final v = e.textEditingValue;
  final s = v.selection;
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: v.text.replaceRange(s.start, s.end, c),
      selection: TextSelection.collapsed(offset: s.start + c.length),
    ),
  );
  await tester.pumpAndSettle();
}

EditableTextState _editable(WidgetTester tester, Finder field) => tester.state(
  find.descendant(of: field, matching: find.byType(EditableText)),
);

/// The caret's line in the field's own, scrolled view: the caret's rect,
/// a line high. The Mac draws its caret a pixel past its line above and
/// below, which no scroll shows on a field's first or last line, and on
/// whole pixels: half of one is no miss.
Rect _caret(EditableTextState e) {
  final r = e.renderEditable;
  final caret = r.getLocalRectForCaret(e.textEditingValue.selection.extent);
  return Rect.fromCenter(
    center: caret.center,
    width: caret.width,
    height: r.preferredLineHeight,
  );
}

/// Whether the field shows the caret's line whole: inside what the field
/// shows of its text, and inside [box] on the screen.
void _expectCaretShown(
  WidgetTester tester,
  Finder field, {
  required Finder box,
  String? reason,
}) {
  final e = _editable(tester, field);
  final caret = _caret(e);
  final view = (Offset.zero & e.renderEditable.size).inflate(0.5);
  final why = '${reason ?? ''} caret $caret in $view';
  expect(caret.top, greaterThanOrEqualTo(view.top), reason: why);
  expect(caret.bottom, lessThanOrEqualTo(view.bottom), reason: why);
  final onScreen = MatrixUtils.transformRect(
    e.renderEditable.getTransformTo(null),
    caret,
  );
  final screen = tester.getRect(box).inflate(0.5);
  expect(screen.contains(onScreen.topLeft), isTrue, reason: why);
  expect(screen.contains(onScreen.bottomRight), isTrue, reason: why);
}

/// A composer [width] wide at the bottom of the window, its box focused: at
/// 640 the chat's, at 380 a side chat's (its text between the + and Send).
Future<(ChatState, Daemon)> _composer(
  WidgetTester tester, {
  double width = 640,
}) async {
  viewport(tester, const Size(1000, 700));
  final d = await FakeDaemon([]).connect(tester);
  final chat = ChatState('c', '/Users/me/garden')
    ..agent = 'claude'
    ..loaded = true;
  d.chats['c'] = chat;
  await tester.pumpWidget(
    themed(
      Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          width: width,
          child: Composer(chat: chat, daemon: d, commands: width >= 400),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.showKeyboard(_field);
  await tester.pumpAndSettle();
  return (chat, d);
}

final Finder _field = find.descendant(
  of: find.byType(Composer),
  matching: find.byType(TextField),
);

void main() {
  setUpAll(loadFonts);

  for (final width in [640.0, 380.0]) {
    final which = width >= 400 ? "the chat's box" : "a side chat's box";

    group(which, () {
      testWidgets('⇧⏎ after a long paste shows the new line', (tester) async {
        final (chat, d) = await _composer(tester, width: width);
        final notes = _notes(300);
        await _paste(tester, notes);
        expect(chat.draft.text.text, notes);
        _expectCaretShown(tester, _field, box: composerBox, reason: 'pasted');
        await _shiftEnter(tester);
        expect(chat.draft.text.text, '$notes\n');
        _expectCaretShown(tester, _field, box: composerBox, reason: '⇧⏎');
        await _shiftEnter(tester);
        expect(chat.draft.text.text, '$notes\n\n');
        _expectCaretShown(tester, _field, box: composerBox, reason: '⇧⏎ ⇧⏎');
        d.dispose();
      }, variant: onMac);

      testWidgets('⇧⏎ on the last line shown, mid-text, shows the new line', (
        tester,
      ) async {
        final (chat, d) = await _composer(tester, width: width);
        await _paste(tester, _notes(300));
        await press(tester, LogicalKeyboardKey.arrowUp, cmd: true); // the top
        final e = _editable(tester, _field);
        final shown = e.renderEditable.size.height;
        while (_caret(e).bottom + e.renderEditable.preferredLineHeight <=
            shown) {
          await press(tester, LogicalKeyboardKey.arrowDown);
        }
        // The line's end: the rest of it goes down with the caret, past a
        // wrap too.
        await press(tester, LogicalKeyboardKey.arrowRight, cmd: true);
        final at = e.textEditingValue.selection.extentOffset;
        _expectCaretShown(tester, _field, box: composerBox, reason: 'before');
        await _shiftEnter(tester);
        expect(e.textEditingValue.selection.extentOffset, at + 1);
        expect(chat.draft.text.text, hasLength(_notes(300).length + 1));
        _expectCaretShown(tester, _field, box: composerBox, reason: 'after');
        d.dispose();
      }, variant: onMac);

      testWidgets('a character that wraps at the bottom shows its line', (
        tester,
      ) async {
        final (_, d) = await _composer(tester, width: width);
        await _paste(tester, _notes(40));
        final e = _editable(tester, _field);
        // Where the caret is in the text, not in what the box shows of it.
        double line() => _caret(e).top + e.renderEditable.offset.pixels;
        final first = line();
        for (var i = 0; line() == first; i++) {
          expect(i, lessThan(400), reason: 'the line never wrapped');
          await _type(tester, e, i.isEven ? 'a' : ' ');
          _expectCaretShown(tester, _field, box: composerBox, reason: '$i');
        }
        d.dispose();
      }, variant: onMac);

      testWidgets('the box grows to its height a line at a time', (
        tester,
      ) async {
        final (_, d) = await _composer(tester, width: width);
        final e = _editable(tester, _field);
        for (var i = 1; i <= 16; i++) {
          await _type(tester, e, 'line $i');
          _expectCaretShown(tester, _field, box: composerBox, reason: '$i');
          await _shiftEnter(tester);
          _expectCaretShown(tester, _field, box: composerBox, reason: '$i ⇧⏎');
        }
        d.dispose();
      }, variant: onMac);
    });
  }

  for (final width in [1700.0, 720.0]) {
    renderTest('the window after a long paste and ⇧⏎, $width wide', (
      tester,
    ) async {
      showDetails.value = false;
      EditableText.debugDeterministicCursor = true; // drawn, not blinking
      addTearDown(() => EditableText.debugDeterministicCursor = false);
      final fake = FakeDaemon([chat('c', 'claude', 'Garden notes')]);
      final d = await openApp(tester, fake, size: Size(width, 900));
      await tester.tap(_field);
      await tester.pumpAndSettle();
      await _paste(tester, _notes(300));
      await _shiftEnter(tester);
      _expectCaretShown(tester, _field, box: composerBox);
      await render(
        tester,
        find.byType(NushiApp),
        'composer-caret-${width.toInt()}',
      );
      await closeView(tester, d);
    }, variant: onMac);
  }

  testWidgets('a message put back at the end of a full box shows its end', (
    tester,
  ) async {
    final (chat, d) = await _composer(tester);
    await _paste(tester, _notes(300));
    chat.draft.put.value = 'And the herbs on the sill.';
    await tester.pumpAndSettle();
    expect(chat.draft.text.text, endsWith('\n\nAnd the herbs on the sill.'));
    _expectCaretShown(tester, _field, box: composerBox);
    d.dispose();
  }, variant: onMac);

  testWidgets('a reply box shows the line ⇧⏎ starts', (tester) async {
    final text = ComposerText();
    addTearDown(text.dispose);
    viewport(tester, const Size(800, 600));
    await tester.pumpWidget(
      themed(
        Align(
          alignment: Alignment.bottomCenter,
          child: ReplyField(
            text,
            autofocus: true,
            onEnter: () {},
            decoration: const InputDecoration(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await _paste(tester, _notes(200));
    _expectCaretShown(tester, field, box: field, reason: 'pasted');
    await _shiftEnter(tester);
    expect(text.text, '${_notes(200)}\n');
    _expectCaretShown(tester, field, box: field, reason: '⇧⏎');
  }, variant: onMac);

  testWidgets("a subagent's box shows the line ⇧⏎ starts", (tester) async {
    final d = await FakeDaemon([]).connect(tester);
    final c = ChatState('c', '/Users/me/garden')
      ..agent = 'claude'
      ..items.add(
        Item(
          id: 'a',
          kind: ItemKind.ITEM_KIND_TOOL_CALL,
          agent: 'Explore',
          agentId: 'ab59',
          title: 'Find the watering notes',
          status: 'in_progress',
          subagent: Subagent(state: 'running'),
        ),
      );
    await tester.pumpWidget(
      themed(SubagentPane(chat: c, daemon: d, id: 'a', onClose: () {})),
    );
    await tester.pump();
    final field = find.byType(TextField);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await _paste(tester, _notes(100));
    _expectCaretShown(tester, field, box: field, reason: 'pasted');
    await _shiftEnter(tester);
    expect(
      tester.widget<TextField>(field).controller!.text,
      '${_notes(100)}\n',
    );
    _expectCaretShown(tester, field, box: field, reason: '⇧⏎');
    await closeView(tester, d);
  }, variant: onMac);
}
