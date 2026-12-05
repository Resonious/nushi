import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/review_cards.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/comment_box.dart';
import 'package:nushi/github/github_review.dart';
import 'package:nushi/native/native.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/spelling/spell_check.dart';
import 'package:nushi/spelling/spell_field.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'pull_fixture.dart';
import 'pull_overview_fixture.dart';
import 'spell_harness.dart';

/// Spell check in the boxes where prose goes to people (ADR 0083's
/// amendment of 2026-12-03): each kind of box marks a misspelt word, opens
/// its menu, takes a pick, keeps ⏎ and its own send key for the menu while
/// it's open, skips code, and follows the Settings switch.

const _fixes = {
  'chekc': ['check', 'chick'],
  'thrid': ['third'],
};

FakeSpeller _speller() =>
    FakeSpeller({'chekc', 'thrid', 'nushid'}, fixes: _fixes);

/// A box opened for a test: its field, whether it sent (posted, saved,
/// handed over), whether it closed, its send key, and what ends it.
typedef _Box = ({
  Finder field,
  bool Function() sent,
  bool Function() closed,
  Future<void> Function(WidgetTester) send,
  Future<void> Function() end,
});

Future<void> _enter(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
}

Future<void> _cmdEnter(WidgetTester tester) =>
    press(tester, LogicalKeyboardKey.enter, cmd: true);

Future<void> _nothing() async {}

/// A comment box (a pull request's conversation and Files changed, a
/// thread's reply, an issue, Jira): ⌘⏎ posts.
Future<_Box> _commentBox(WidgetTester tester) async {
  final posted = <String>[];
  var cancelled = false;
  await tester.pumpWidget(
    themed(
      CommentBox(
        autofocus: true,
        onPost: (md) async => posted.add(md),
        onCancel: () => cancelled = true,
      ),
    ),
  );
  return (
    field: find.byType(TextField),
    sent: () => posted.isNotEmpty,
    closed: () => cancelled,
    send: _cmdEnter,
    end: _nothing,
  );
}

/// A review comment in a chat's Changes: ⏎ saves it.
Future<_Box> _reviewComment(WidgetTester tester, {ChatState? chat}) async {
  final saved = <String>[];
  var dropped = false;
  final text = ComposerText();
  addTearDown(text.dispose);
  await tester.pumpWidget(
    themed(
      SpellChat(
        chat,
        child: ReviewCommentBox(
          lines: 'Line 3',
          controller: text,
          onSave: saved.add,
          onCancel: () => dropped = true,
        ),
      ),
    ),
  );
  await tester.pump();
  return (
    field: find.byType(TextField),
    sent: () => saved.isNotEmpty,
    closed: () => dropped,
    send: _enter,
    end: _nothing,
  );
}

/// A reply to a selection of the transcript: ⏎ hands it to the composer.
Future<_Box> _replyBox(WidgetTester tester) async {
  final replies = <Reply>[];
  var closed = false;
  await tester.pumpWidget(
    themed(
      ReplyBox(
        quote: 'The cache warms up at start.',
        onReply: replies.add,
        onClose: () => closed = true,
      ),
    ),
  );
  await tester.pump();
  return (
    field: find.byType(TextField),
    sent: () => replies.isNotEmpty,
    closed: () => closed,
    send: _enter,
    end: _nothing,
  );
}

/// The review's summary, in its dialog: nothing sends it but its button;
/// ⌘⏎ is tried all the same.
Future<_Box> _reviewSummary(WidgetTester tester) async {
  final fake = FakeDaemon([]);
  final d = await fake.connect(tester);
  late BuildContext context;
  await tester.pumpWidget(
    themed(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox.expand();
        },
      ),
    ),
  );
  unawaited(submitReview(context, d, overviewPull(), onDone: () async {}));
  await tester.pumpAndSettle();
  final field = find.byType(TextField);
  return (
    field: field,
    sent: () => fake.calls.whereType<SubmitGitHubReviewRequest>().isNotEmpty,
    closed: () => field.evaluate().isEmpty,
    send: _cmdEnter,
    end: () => closeView(tester, d),
  );
}

/// A pull request's description, being edited on its tab: ⌘⏎ saves.
Future<_Box> _description(WidgetTester tester) async {
  final (d, fake) = await openPullTab(tester, overviewPull()..canEdit = true);
  await tester.tap(find.byKey(const ValueKey('edit description')));
  await tester.pumpAndSettle();
  final field = find.byKey(const ValueKey('description field'));
  return (
    field: field,
    sent: () => fake.calls.whereType<EditGitHubPullRequest>().isNotEmpty,
    closed: () => field.evaluate().isEmpty,
    send: _cmdEnter,
    end: () async => d.dispose(),
  );
}

final Map<String, Future<_Box> Function(WidgetTester)> _kinds = {
  'a comment box': _commentBox,
  'a review comment in Changes': _reviewComment,
  'a reply box': _replyBox,
  "the review's summary": _reviewSummary,
  "a pull request's description": _description,
};

ComposerText _text(WidgetTester tester, _Box box) =>
    tester.widget<TextField>(box.field).controller! as ComposerText;

List<String> _flagged(WidgetTester tester, _Box box) => [
  for (final m in _text(tester, box).marks) m.word,
];

RenderEditable _editable(WidgetTester tester, _Box box) => tester
    .state<EditableTextState>(
      find.descendant(of: box.field, matching: find.byType(EditableText)),
    )
    .renderEditable;

/// The words drawn with the dotted underline.
List<String> _underlined(WidgetTester tester, _Box box) {
  final found = <String>[];
  _editable(tester, box).text!.visitChildren((span) {
    final style = span.style;
    if (span is TextSpan &&
        style?.decoration == TextDecoration.underline &&
        style?.decorationStyle == TextDecorationStyle.dotted) {
      found.add(span.text!);
    }
    return true;
  });
  return found;
}

Future<void> _type(WidgetTester tester, _Box box, String text) async {
  await tester.enterText(box.field, text);
  await tester.pump();
  await checked(tester);
}

Future<void> _clickWord(WidgetTester tester, _Box box, String word) async {
  final start = _text(tester, box).text.indexOf(word);
  final editable = _editable(tester, box);
  final rect = editable
      .getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: start + word.length),
      )
      .first
      .toRect();
  await tester.tapAt(
    editable.localToGlobal(rect.center),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
}

bool _menuOpen(WidgetTester tester, _Box box) =>
    _text(tester, box).spell!.menu.controller.isOpen;

/// A test of [kind] on a fake Mac's speller, which goes when it ends.
void _boxTest(
  String name,
  String kind,
  Future<void> Function(WidgetTester, _Box, FakeSpeller) body,
) => testWidgets('$kind: $name', (tester) async {
  final speller = _speller();
  native.speller = speller;
  final box = await _kinds[kind]!(tester);
  await body(tester, box, speller);
  await box.end();
}, variant: onMac);

void main() {
  setUpAll(loadFonts);

  for (final kind in _kinds.keys) {
    group(kind, () {
      _boxTest('a misspelt word gets its mark', kind, (tester, box, _) async {
        await _type(tester, box, 'please chekc this ');
        expect(_flagged(tester, box), ['chekc']);
        expect(_underlined(tester, box), ['chekc']);
      });

      _boxTest('a click opens its menu, and a pick replaces the word', kind, (
        tester,
        box,
        _,
      ) async {
        await _type(tester, box, 'please chekc this ');
        await _clickWord(tester, box, 'chekc');
        expect(_menuOpen(tester, box), isTrue);
        await tester.tap(find.widgetWithText(MenuItemButton, 'chick'));
        await tester.pumpAndSettle();
        expect(_text(tester, box).text, 'please chick this ');
        expect(_flagged(tester, box), isEmpty);
        expect(box.sent(), isFalse);
      });

      _boxTest(
        "⏎ and the send key in the open menu pick, and don't send",
        kind,
        (tester, box, _) async {
          await _type(tester, box, 'chekc and thrid ');
          await _clickWord(tester, box, 'chekc');
          await _enter(tester);
          expect(_text(tester, box).text, 'check and thrid ');
          await _clickWord(tester, box, 'thrid');
          expect(_menuOpen(tester, box), isTrue);
          await box.send(tester);
          expect(_text(tester, box).text, 'check and third ');
          expect(_menuOpen(tester, box), isFalse);
          expect(box.sent(), isFalse);
        },
      );

      _boxTest('Esc in the open menu closes it, not the box', kind, (
        tester,
        box,
        _,
      ) async {
        await _type(tester, box, 'please chekc this ');
        await _clickWord(tester, box, 'chekc');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(box.closed(), isFalse);
        expect(_menuOpen(tester, box), isFalse);
        expect(_text(tester, box).text, 'please chekc this ');
      });

      _boxTest('a word in backticks is not marked', kind, (
        tester,
        box,
        speller,
      ) async {
        await _type(tester, box, 'run `chekc` and chekc ');
        final marks = _text(tester, box).marks;
        expect([for (final m in marks) m.start], [16]);
        expect(_underlined(tester, box), ['chekc']);
      });

      _boxTest('the Settings switch off means no marks', kind, (
        tester,
        box,
        speller,
      ) async {
        checkSpelling.value = false;
        await _type(tester, box, 'please chekc this ');
        expect(_flagged(tester, box), isEmpty);
        expect(_underlined(tester, box), isEmpty);
        expect(speller.asked, isEmpty);
      });
    });
  }

  testWidgets('a box sends as ever once the menu is closed', (tester) async {
    native.speller = _speller();
    final box = await _commentBox(tester);
    await _type(tester, box, 'please chekc this ');
    await _cmdEnter(tester);
    expect(box.sent(), isTrue);
  }, variant: onMac);

  group("the chat's agent's words", () {
    Item agent(String text) =>
        Item(kind: ItemKind.ITEM_KIND_AGENT_MESSAGE, text: text);

    testWidgets('are known in a box in its view', (tester) async {
      native.speller = _speller();
      final chat = ChatState('c', '/Users/me/project')
        ..items.add(agent('The nushid daemon is up.'))
        ..revision += 1;
      final box = await _reviewComment(tester, chat: chat);
      await _type(tester, box, 'nushid chekc ');
      expect(_flagged(tester, box), ['chekc']);
    }, variant: onMac);

    testWidgets('are not, in a box of no chat', (tester) async {
      native.speller = _speller();
      final box = await _reviewComment(tester);
      await _type(tester, box, 'nushid chekc ');
      expect(_flagged(tester, box), ['nushid', 'chekc']);
    }, variant: onMac);
  });
}
