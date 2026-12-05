import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/controls/toast.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/github/send_to_agent.dart';
import 'package:nushi/github/send_where.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'pull_fixture.dart';

// The Pull request tab's Send to agent into the side chat's box
// (2026-12-02): the same cards, a ▾ only while the chat has a side
// chat, and a press still fills the chat's box.

Finder _toast(String s) =>
    find.descendant(of: find.byType(ToastLine), matching: find.text(s));

void main() {
  setUpAll(loadFonts);

  testWidgets("an arrow alone: a click sends to the chat's box, a "
      "right-click offers the side chat's, only with one", (tester) async {
    final sent = <SendTo>[];
    Future<void> show({required bool side}) => tester.pumpWidget(
      themed(
        Center(
          child: SendToAgent(
            side: side,
            onSend: (_, _, to) => sent.add(to),
            child: SendIcon(
              () async => commentReply(said('ada', 'Hm.')),
              what: "@ada's comment",
            ),
          ),
        ),
      ),
    );
    final arrow = find.byIcon(Icons.subdirectory_arrow_right);
    await show(side: false);
    await tester.tap(arrow, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('Send to side chat'), findsNothing);
    await show(side: true);
    await tester.tap(arrow);
    await tester.pumpAndSettle();
    await tester.tap(arrow, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send to side chat'));
    await tester.pumpAndSettle();
    expect(sent, [SendTo.chat, SendTo.side]);
  });

  testWidgets('Send 6 to agent: no ▾ without a side chat; with one, its ▾ '
      "fills the side chat's box and shows it, a press the chat's", (
    tester,
  ) async {
    final (d, _) = await openPullTab(tester, fixturePull());
    final chat = d.chats['c']!;
    final mergeCard = find.byKey(const ValueKey('merge-card'));
    Finder inCard(Finder f) => find.descendant(of: mergeCard, matching: f);
    expect(inCard(find.byType(SplitButton)), findsNothing);
    expect(find.text('Send to side chat'), findsNothing);

    final side = ChatState('s', chat.folder)..title = 'Side';
    chat
      ..side.value = side
      ..sideHidden.value = true;
    await tester.pumpAndSettle();
    expect(inCard(find.byType(SplitButton)), findsOne);
    await tester.tap(
      inCard(find.byTooltip('Send to the chat or its side chat')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send to side chat'));
    await tester.pumpAndSettle();
    expect(side.draft.replies.value, hasLength(6));
    expect(
      side.draft.replies.value.first.from,
      endsWith('on PR octo/tally#537 (GitHub), my pull request:'),
    );
    expect(chat.draft.replies.value, isEmpty);
    expect(chat.sideHidden.value, isFalse);
    // The bar at the foot counts the chat's box only: a toast says it.
    expect(_toast("Added 6 to the side chat's box"), findsOne);

    // The button itself: the chat's box, the same cards allowed there too.
    await tester.tap(find.text('Send 6 to agent'));
    await tester.pumpAndSettle();
    expect(chat.draft.replies.value, hasLength(6));
    expect(side.draft.replies.value, hasLength(6));

    // Again into the side chat's: all there already, and the toast says
    // which box.
    await tester.tap(
      inCard(find.byTooltip('Send to the chat or its side chat')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send to side chat'));
    await tester.pumpAndSettle();
    expect(_toast("All 6 are in the side chat's box already"), findsOne);
    expect(side.draft.replies.value, hasLength(6));

    // Its Go to chat shows the transcript, the side chat beside it.
    await tester.tap(find.widgetWithText(Button, 'Go to chat').last);
    await tester.pumpAndSettle();
    expect(chat.tab.value, ChatTab.chat);

    // Gone: the ▾ goes with it.
    chat.side.value = null;
    chat.tab.value = ChatTab.pull;
    await tester.pumpAndSettle();
    expect(inCard(find.byType(SplitButton)), findsNothing);
    d.dispose();
  }, variant: onMac);

  testWidgets("a comment's ⋯ has Send to side chat only with a side chat", (
    tester,
  ) async {
    final (d, _) = await openPullTab(tester, fixturePull());
    final chat = d.chats['c']!;
    final side = ChatState('s', chat.folder);
    chat.side.value = side;
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('segment comments')));
    await tester.pumpAndSettle();
    final more = find.byTooltip('More');
    expect(more, findsWidgets);
    await tester.tap(more.first);
    await tester.pumpAndSettle();
    expect(find.text('Send to agent'), findsWidgets);
    await tester.tap(find.text('Send to side chat'));
    await tester.pumpAndSettle();
    expect(side.draft.replies.value, hasLength(1));
    expect(chat.draft.replies.value, isEmpty);
    d.dispose();
  }, variant: onMac);

  // The tab with a side chat, wide and narrow, its ▾'s menu open.
  for (final b in Brightness.values) {
    for (final width in [1700.0, 720.0]) {
      final name = 'send_side_pull_${width.toInt()}_${b.name}';
      renderTest(name, (tester) async {
        final (d, _) = await openPullTab(tester, fixturePull(), brightness: b);
        // Opened wide: narrow, the header picks its tab from a menu.
        viewport(tester, Size(width, 900), brightness: b);
        final chat = d.chats['c']!;
        chat
          ..side.value = ChatState('s', chat.folder)
          ..sideHidden.value = true;
        await tester.pumpAndSettle();
        await render(tester, find.byType(MaterialApp).first, name);
        await tester.tap(
          find.byTooltip('Send to the chat or its side chat').first,
        );
        await tester.pumpAndSettle();
        await render(tester, find.byType(MaterialApp).first, '${name}_menu');
        d.dispose();
      }, variant: onMac);
    }
  }
}
