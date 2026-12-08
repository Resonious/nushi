import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/actions/app_actions.dart';
import 'package:nushi/changes/changes_bar.dart';
import 'package:nushi/changes/review.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/send_where.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// Send to agent into the side chat's box (2026-12-02): a ▾
// beside Changes' Send to agent while the chat has a side chat; pressing
// the button itself still fills the chat's box.

ReviewComment _comment(
  String id,
  int line,
  String quote,
  String text, {
  String where = 'uncommitted',
}) => ReviewComment(
  id: id,
  where: where,
  path: 'oven.go',
  old: false,
  start: line,
  end: line,
  quote: quote,
  text: text,
);

const _oven =
    'package oven\n\nfunc Bake(loaves int) int {\n\treturn loaves * 2\n}\n';

/// The app on chat c's Changes, two review comments on oven.go not sent;
/// with [side], a side chat, hidden.
Future<Daemon> _app(WidgetTester tester, {required bool side}) async {
  viewport(tester, const Size(1700, 640), brightness: Brightness.dark);
  showDetails.value = false;
  final fake = FakeDaemon([chat('c', 'claude', 'Sourdough')])
    ..answer = (input) => switch (input) {
      GetFolderStatusRequest() => GetFolderStatusResponse(
        git: true,
        branch: 'sourdough',
        defaultBase: 'main',
      ),
      GetDiffRequest() => GetDiffResponse(
        files: [
          FileChange(
            path: 'oven.go',
            oldText: 'package oven\n',
            newText: _oven,
            added: 4,
          ),
        ],
      ),
      _ => null,
    };
  final d = await fake.connect(tester);
  setComments('c', [
    _comment('1', 4, '\treturn loaves * 2', 'Proof it first.'),
    _comment('2', 3, 'func Bake(loaves int) int {', 'Name it BakeAll.'),
  ]);
  final c = d.chats['c']!;
  if (side) {
    c.side.value = ChatState('s', c.folder)..title = 'Side';
    c.sideHidden.value = true;
  }
  c.tab.value = ChatTab.changes;
  d.select('c');
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return d;
}

Finder get _bar => find.byType(ChangesBar);

Finder _inBar(Finder f) => find.descendant(of: _bar, matching: f);

void main() {
  setUpAll(loadFonts);

  group('sendTarget', () {
    test("the chat's box, or its side chat's, shown", () {
      final chat = ChatState('c', '/bakery');
      expect(sendTarget(chat, .chat), same(chat));
      // None: nothing, not the chat's box either.
      expect(sendTarget(chat, .side), isNull);
      final side = ChatState('s', '/bakery')..done = true;
      chat
        ..side.value = side
        ..sideHidden.value = true;
      expect(sendTarget(chat, .side), same(side));
      expect(chat.sideHidden.value, isFalse);
      expect(side.done, isFalse);
      // The chat's own leaves the side chat as it was.
      chat.sideHidden.value = true;
      expect(sendTarget(chat, .chat), same(chat));
      expect(chat.sideHidden.value, isTrue);
    });

    test('the toast names the box', () {
      expect(sentWords(2, 2, '', to: .side), "Added 2 to the side chat's box");
      expect(
        sentWords(1, 1, 'CI / bake', to: .side),
        "Added to the side chat's box: CI / bake",
      );
      expect(
        sentWords(1, 0, 'CI / bake'),
        "Already in the chat's box: CI / bake",
      );
    });
  });

  testWidgets('no side chat: Send to agent as ever, no ▾', (tester) async {
    final d = await _app(tester, side: false);
    expect(_inBar(find.byType(SplitButton)), findsNothing);
    // Send to agent's, and Push (the chat's own branch).
    expect(_inBar(find.byType(Button)), findsNWidgets(2));
    expect(_inBar(find.byKey(const ValueKey('push'))), findsOne);
    expect(_inBar(find.byIcon(Icons.keyboard_arrow_down)), findsNothing);
    expect(_inBar(find.text('Send to agent (2)')), findsOne);
    expect(
      chatActions(
        tester.element(_bar),
        d,
        d.chats['c'],
      ).where((a) => a.act == .sendCommentsSide).single.enabled,
      isFalse,
    );
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("with a side chat: the button fills the chat's box, its ▾ "
      "the side chat's, which shows", (tester) async {
    final d = await _app(tester, side: true);
    final chat = d.chats['c']!;
    final side = chat.side.value!;
    expect(_inBar(find.byType(SplitButton)), findsOne);
    expect(
      chatActions(
        tester.element(_bar),
        d,
        chat,
      ).where((a) => a.act == .sendCommentsSide).single.enabled,
      isTrue,
    );

    // The ▾'s second choice: the side chat's box, shown, the chat's empty.
    await tester.tap(find.byTooltip('Send to the chat or its side chat'));
    await tester.pumpAndSettle();
    expect(find.text('Send to chat'), findsOne);
    await tester.tap(find.text('Send to side chat'));
    await tester.pumpAndSettle();
    expect(side.draft.replies.value.map((r) => r.text), [
      'Proof it first.',
      'Name it BakeAll.',
    ]);
    expect(side.draft.replies.value.first.from, myReviewComments);
    expect(chat.draft.replies.value, isEmpty);
    expect(chat.sideHidden.value, isFalse);
    expect(chat.tab.value, ChatTab.chat);
    expect(find.text("Added 2 to the side chat's box"), findsOne);
    expect(unsentComments('c'), isEmpty);

    // In the side chat's box they still wait: a read of the files while
    // idle keeps them.
    filesRead(chat, 'uncommitted', [
      FileChange(path: 'oven.go', newText: 'package oven\n'),
    ], idle: true);
    expect(commentsOf('c'), hasLength(2));

    // One taken out of the side chat's box goes, as from the chat's.
    side.draft.replies.value = [side.draft.replies.value.first];
    await tester.pump(const Duration(seconds: 3));
    expect(commentsOf('c').map((c) => c.id), ['1']);

    // The button itself: the chat's box.
    setComments('c', [
      ...commentsOf('c'),
      _comment('3', 3, 'func Bake(loaves int) int {', 'Bake it hotter.'),
    ]);
    chat.tab.value = ChatTab.changes;
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send to agent (1)'));
    await tester.pumpAndSettle();
    expect(chat.draft.replies.value.map((r) => r.text), ['Bake it hotter.']);
    expect(side.draft.replies.value, hasLength(1));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('the side chat ends while the ▾ is open: nothing is sent', (
    tester,
  ) async {
    final d = await _app(tester, side: true);
    final chat = d.chats['c']!;
    // The palette's action, as it was listed while the side chat was.
    final action = chatActions(
      tester.element(_bar),
      d,
      chat,
    ).where((a) => a.act == .sendCommentsSide).single;
    await tester.tap(find.byTooltip('Send to the chat or its side chat'));
    await tester.pumpAndSettle();
    expect(find.text('Send to side chat'), findsOne);
    chat.side.value = null;
    await tester.pumpAndSettle();
    // The ▾ goes with it, its menu too.
    expect(find.text('Send to side chat'), findsNothing);
    expect(_inBar(find.byType(SplitButton)), findsNothing);
    expect(_inBar(find.text('Send to agent (2)')), findsOne);
    // Picked after it ended: nothing goes, not to the chat either.
    await action.run();
    await tester.pumpAndSettle();
    expect(find.text(sideEnded), findsOne);
    expect(chat.draft.replies.value, isEmpty);
    expect(unsentComments('c'), hasLength(2));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("over the chat's box: Send to side chat beside Send to "
      'agent, only with a side chat', (tester) async {
    final d = await _app(tester, side: false);
    final chat = d.chats['c']!;
    chat.tab.value = ChatTab.chat;
    await tester.pumpAndSettle();
    expect(find.text('Send to agent'), findsOne);
    expect(find.text('Send to side chat'), findsNothing);
    final side = ChatState('s', chat.folder);
    chat
      ..side.value = side
      ..sideHidden.value = true;
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send to side chat'));
    await tester.pumpAndSettle();
    expect(side.draft.replies.value, hasLength(2));
    expect(chat.sideHidden.value, isFalse);
    await closeView(tester, d);
  }, variant: onMac);

  test("a related worktree's comments go to the side chat named, and a "
      'side chat mid-turn takes them into its box', () {
    const tree = '/bakery/.claude/worktrees/rye';
    final chat = ChatState('w', '/bakery');
    addTearDown(() => setComments('w', []));
    chat.related.take([
      RelatedWorktree(path: tree, branch: 'rye', state: 'present'),
    ]);
    final side = ChatState('ws', '/bakery')..started = DateTime(2026);
    chat.side.value = side;
    setComments('w', [
      _comment('1', 1, 'package oven', 'Mind the crust.'),
      _comment(
        '2',
        1,
        'package oven',
        'Rye needs longer.',
        where: whereIn('uncommitted', worktree: tree),
      ),
    ]);
    expect(reviewToBox(chat, into: sendTarget(chat, .side)), 2);
    final cards = side.draft.replies.value;
    expect(cards.map((r) => r.text), ['Mind the crust.', 'Rye needs longer.']);
    expect(cards.first.from, myReviewComments);
    expect(
      cards.last.from,
      'My review comments on the changes in the worktree '
      '`$tree` on branch `rye`, its paths relative to that folder:',
    );
    expect(chat.draft.replies.value, isEmpty);
  });
}
