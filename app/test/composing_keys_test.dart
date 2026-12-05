import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/composer/draft.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/controls/inline_edit.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/comment_box.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/transcript/questions/question_card.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// While an input method composes (Japanese: the reading typed, its
// candidate not yet chosen), Enter commits the candidate, Esc cancels it
// and the arrows and Tab move through the candidates: the keys are the
// input method's. A key reaches Flutter's handlers first on macOS and
// Linux, and goes on to the input method only unhandled, so no box, and
// nothing around it, may act on one then (composing.dart). Each box here
// is given marked text, as the platform's text input would set it, and
// each key must come back unhandled with nothing done; with the text
// committed, the same keys do their work again.

/// The keys an input method uses while composing, as they're pressed.
const _keys = <LogicalKeyboardKey>[
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.escape,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.tab,
];

/// Puts [text] in [field] as marked text not yet committed: all of it,
/// or from [from] on.
TextEditingController _composing(
  WidgetTester tester,
  Finder field,
  String text, {
  int from = 0,
}) => tester.widget<TextField>(field).controller!
  ..value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
    composing: TextRange(start: from, end: text.length),
  );

/// Commits what [c] composes: its text stays, nothing is marked.
void _commit(TextEditingController c) =>
    c.value = c.value.copyWith(composing: TextRange.empty);

/// Presses each of [_keys] (with the command key held where [cmd]) and
/// expects each to be left unhandled, for the input method.
Future<void> _leftToInputMethod(WidgetTester tester, {bool cmd = false}) async {
  final command = switch (conventions.commandKey) {
    CommandKey.meta => LogicalKeyboardKey.metaLeft,
    CommandKey.control => LogicalKeyboardKey.controlLeft,
  };
  for (final k in _keys) {
    if (cmd) await tester.sendKeyDownEvent(command);
    // Straight to the framework: left unhandled, the key is the input
    // method's, which takes it. (The test's Mac text input would run the
    // key's command, as with no input method: Tab's insertTab:, Esc's
    // cancelOperation:.)
    final handled =
        await KeyEventSimulator.simulateKeyDownEvent(k) |
        await KeyEventSimulator.simulateKeyUpEvent(k);
    if (cmd) await tester.sendKeyUpEvent(command);
    await tester.pump();
    expect(handled, isFalse, reason: '${k.keyLabel} was taken');
  }
}

/// [child] in a box that counts the keys of [_keys] reaching it, as a
/// pane's Esc or a dialog's keys would take them.
Widget _counted(Widget child, List<LogicalKeyboardKey> reached) =>
    CallbackShortcuts(
      bindings: {
        for (final k in _keys) SingleActivator(k): () => reached.add(k),
      },
      child: child,
    );

void main() {
  setUpAll(loadFonts);

  testWidgets('the composer: Enter commits, never sends; no completion, '
      'no history, no Esc around it; committed, Tab and Enter work', (
    tester,
  ) async {
    viewport(tester, const Size(640, 260));
    final folder = Directory.systemTemp.createTempSync('composing').path;
    addTearDown(() => Directory(folder).deleteSync(recursive: true));
    final fake = FakeDaemon([]);
    final d = await fake.connect(tester);
    addTearDown(d.dispose);
    final chat = ChatState('c', folder)
      ..agent = 'claude'
      ..loaded = true
      ..commands = [Command(name: 'review', description: 'Review the diff')];
    d.chats['c'] = chat;
    final reached = <LogicalKeyboardKey>[];
    await tester.pumpWidget(
      themed(
        _counted(
          Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [Composer(chat: chat, daemon: d)],
          ),
          reached,
        ),
      ),
    );
    await tester.pump();
    final field = find.descendant(
      of: find.byType(Composer),
      matching: find.byType(TextField),
    );
    await tester.tap(field);
    await tester.pump();
    Iterable<SendPromptRequest> sent() =>
        fake.calls.whereType<SendPromptRequest>();

    // A command being written: "/re", its "re" still marked.
    final c = _composing(tester, field, '/re', from: 1);
    await tester.pump();
    await _leftToInputMethod(tester);
    await _leftToInputMethod(tester, cmd: true);
    expect(c.text, '/re', reason: 'no completion taken');
    expect(sent(), isEmpty);
    expect(reached, isEmpty);

    // A sentence in Japanese, all of it marked.
    _composing(tester, field, '明日の会議は十時からです');
    await tester.pump();
    await _leftToInputMethod(tester);
    await _leftToInputMethod(tester, cmd: true);
    expect(c.text, '明日の会議は十時からです');
    expect(sent(), isEmpty);
    expect(reached, isEmpty);

    // Committed: Enter sends it.
    _commit(c);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(sent().single.text, '明日の会議は十時からです');

    // And Tab takes a completion once "/re" is committed.
    _composing(tester, field, '/re', from: 1);
    await tester.pump();
    await _leftToInputMethod(tester);
    expect(c.text, '/re');
    _commit(c);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(c.text, startsWith('/review'));
  }, variant: macAndLinux);

  testWidgets('a comment box: ⌘⏎ commits, never posts; Esc cancels the '
      'composition, not the box', (tester) async {
    final posted = <String>[];
    var cancelled = 0;
    final reached = <LogicalKeyboardKey>[];
    await tester.pumpWidget(
      themed(
        _counted(
          CommentBox(
            autofocus: true,
            onCancel: () => cancelled++,
            onPost: (md) async => posted.add(md),
          ),
          reached,
        ),
      ),
    );
    await tester.pump();
    final c = _composing(tester, find.byType(TextField), 'ここは定数にします');
    await tester.pump();
    await _leftToInputMethod(tester);
    await _leftToInputMethod(tester, cmd: true);
    expect(posted, isEmpty);
    expect(cancelled, 0);
    expect(reached, isEmpty);

    _commit(c);
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter, cmd: true);
    expect(posted, ['ここは定数にします']);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(cancelled, 1);
  }, variant: macAndLinux);

  testWidgets('a reply: Enter commits, never adds it; Esc keeps the box', (
    tester,
  ) async {
    final replies = <Reply>[];
    var closed = 0;
    await tester.pumpWidget(
      themed(
        ReplyBox(
          quote: 'The cache is cleared on every start.',
          onReply: replies.add,
          onClose: () => closed++,
        ),
      ),
    );
    await tester.pump();
    final c = _composing(tester, find.byType(TextField), 'なぜ毎回消すのですか');
    await tester.pump();
    await _leftToInputMethod(tester);
    expect(replies, isEmpty);
    expect(closed, 0);

    _commit(c);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(replies.single.text, 'なぜ毎回消すのですか');
    expect(closed, 1);
  }, variant: macAndLinux);

  testWidgets("a question card's note: Esc keeps the pick, the arrows "
      "don't move it, Enter sends nothing", (tester) async {
    List<FieldAnswer>? answered;
    final draft = QuestionDraft()
      ..picked['format'] = ['PDF']
      ..text['format_note'] = TextEditingController();
    await tester.pumpWidget(
      themed(
        QuestionCard(
          Item(
            id: 'q',
            kind: ItemKind.ITEM_KIND_QUESTION,
            status: 'pending',
            text: 'One thing about the report',
            fields: [
              Field(
                id: 'format',
                title: 'Format',
                description: 'Which format should the report use?',
                type: FieldType.FIELD_TYPE_CHOICE,
                options: [
                  Option(id: 'PDF', name: 'PDF'),
                  Option(id: 'CSV', name: 'CSV'),
                ],
              ),
              Field(
                id: 'format_note',
                title: 'Other',
                type: FieldType.FIELD_TYPE_TEXT,
                otherFor: 'format',
                note: true,
              ),
            ],
          ),
          agent: 'Claude',
          draft: draft,
          onAnswer: (a) async => answered = a,
        ),
      ),
    );
    await tester.pump();
    final field = find.byType(TextField);
    await tester.tap(field);
    await tester.pump();
    final c = _composing(tester, field, '横向きで');
    await tester.pump();
    await _leftToInputMethod(tester);
    expect(
      draft.picked['format'],
      ['PDF'],
      reason:
          'neither unpicked nor '
          'moved',
    );
    expect(answered, isNull);
    expect(c.text, '横向きで');

    // Committed: Esc unpicks, as before.
    _commit(c);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(draft.picked['format'], isEmpty);
  }, variant: macAndLinux);

  testWidgets('an inline edit: Esc cancels the composition, not the edit; '
      'Enter commits it, then saves', (tester) async {
    final done = <String?>[];
    final reached = <LogicalKeyboardKey>[];
    await tester.pumpWidget(
      themed(
        _counted(
          Center(
            child: SizedBox(
              width: 240,
              child: InlineEdit(text: '', onDone: done.add),
            ),
          ),
          reached,
        ),
      ),
    );
    await tester.pump();
    final c = _composing(tester, find.byType(TextField), '検索の修正');
    await tester.pump();
    await _leftToInputMethod(tester);
    expect(done, isEmpty);
    expect(reached, isEmpty);

    // Committed: Enter (the platform's done) saves it.
    _commit(c);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(done, ['検索の修正']);
  }, variant: macAndLinux);
}
