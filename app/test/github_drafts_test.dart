import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:diff_view/diff_view.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/diff_box.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/comment_box.dart';
import 'package:nushi/github/github_items.dart';
import 'package:nushi/github/github_review.dart';
import 'package:nushi/github/github_thread.dart';
import 'package:nushi/github/github_view.dart';

import 'fake_daemon.dart';
import 'github_fixture.dart' show openView, pull;
import 'harness.dart';

/// The GitHub view in the chat's place as the app has it (main.dart's
/// main area): gone while a chat shows, back when GitHub is.
Future<void> _inPlace(WidgetTester tester, Daemon d) async {
  d.go(const GitHubPlace());
  await tester.pumpWidget(
    themed(
      ListenableBuilder(
        listenable: d,
        builder: (_, _) => switch (d.place) {
          GitHubPlace() => GitHubView(d),
          _ => const Text('A chat'),
        },
      ),
      banner: false,
    ),
  );
  await tester.pumpAndSettle();
}

/// A look at a chat, and back to GitHub.
Future<void> _lookAtChat(WidgetTester tester, Daemon d) async {
  d.go(const ChatPlace());
  await tester.pumpAndSettle();
  expect(find.byType(TextField), findsNothing);
  d.go(const GitHubPlace());
  await tester.pumpAndSettle();
}

/// Pull request 1's Files tab, in place.
Future<(FakeDaemon, Daemon)> _files(
  WidgetTester tester, {
  Object? Function(Object input)? more,
}) async {
  final (fake, d) = await openView(
    tester,
    size: const Size(1300, 1400),
    more: more,
  );
  await _inPlace(tester, d);
  await tester.tap(find.text('Add Sub and Neg'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Files changed  3'));
  await tester.pumpAndSettle();
  return (fake, d);
}

Finder _box(String text) => find.widgetWithText(TextField, text);

/// Thread [id]'s draft.
String _draft(String id) => commentDraft(
  threadDraft(pull().item.ref, pull().threads.firstWhere((x) => x.id == id)),
);

Future<void> _post(WidgetTester tester) async {
  await press(tester, LogicalKeyboardKey.enter, cmd: true);
}

void main() {
  setUpAll(loadFonts);

  testWidgets("a thread's reply outlives a look at a chat; another "
      "thread's is its own", (tester) async {
    final (fake, d) = await _files(tester);
    await tester.tap(find.text('Reply').first); // line 5's thread
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Half a reply');
    await _lookAtChat(tester, d);
    // Back on Files, the box open with the text: one draft.
    expect(_box('Half a reply'), findsOneWidget);
    expect(_draft('T1'), 'Half a reply');
    // The outdated thread's box starts empty, and keeps its own.
    Finder inT2(Finder f) =>
        find.descendant(of: find.byKey(const ValueKey('T2')), matching: f);
    await tester.ensureVisible(inT2(find.text('Reply')));
    await tester.tap(inT2(find.text('Reply')));
    await tester.pumpAndSettle();
    final empty = inT2(find.byType(TextField));
    expect(tester.widget<TextField>(empty).controller!.text, isEmpty);
    await tester.enterText(empty, 'About -a');
    await _lookAtChat(tester, d);
    expect(_draft('T1'), 'Half a reply');
    expect(_draft('T2'), 'About -a');
    expect(_box('Half a reply'), findsWidgets);
    expect(_box('About -a'), findsWidgets);
    expect(fake.calls.whereType<ReplyGitHubThreadRequest>(), isEmpty);
    await closeView(tester, d);
  });

  testWidgets('a reply posted is gone from its box; one GitHub refused '
      'stays', (tester) async {
    var refuse = true;
    final (fake, d) = await _files(
      tester,
      more: (input) => input is ReplyGitHubThreadRequest && refuse
          ? throw ConnectException(Code.unavailable, 'GitHub is down')
          : null,
    );
    await tester.tap(find.text('Reply').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Fixed it.');
    await _post(tester);
    expect(find.text('GitHub is down'), findsOneWidget);
    await _lookAtChat(tester, d);
    expect(_draft('T1'), 'Fixed it.');
    expect(_box('Fixed it.'), findsWidgets);
    // Posted now: the draft goes.
    refuse = false;
    await tester.showKeyboard(_box('Fixed it.').first);
    await _post(tester);
    // The refused one never reached the fake's calls.
    expect(
      fake.calls.whereType<ReplyGitHubThreadRequest>().single.body,
      'Fixed it.',
    );
    expect(_draft('T1'), isEmpty);
    await _lookAtChat(tester, d);
    expect(_box('Fixed it.'), findsNothing);
    await closeView(tester, d);
  });

  testWidgets('emptied or cancelled, a reply is gone', (tester) async {
    final (_, d) = await _files(tester);
    await tester.tap(find.text('Reply').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Never mind');
    await tester.enterText(find.byType(TextField).first, '');
    expect(_draft('T1'), isEmpty);
    await tester.enterText(find.byType(TextField).first, 'Never mind');
    await tester.tap(find.text('Cancel').first);
    await tester.pumpAndSettle();
    expect(_draft('T1'), isEmpty);
    await _lookAtChat(tester, d);
    expect(_box('Never mind'), findsNothing);
    await closeView(tester, d);
  });

  testWidgets("an inline comment being written, the pull request's comment "
      "and the review's text outlive a look at a chat", (tester) async {
    final (fake, d) = await _files(tester);
    // Lines 3–4 picked, a comment begun.
    tester.widget<DiffBox>(find.byType(DiffBox)).onLines!(
      const LineSelection(side: PaneSide.neu, anchor: 2, focus: 3),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Call it Minus?');
    await _lookAtChat(tester, d);
    expect(find.text('Lines 3–4: a comment of your review'), findsOneWidget);
    expect(_box('Call it Minus?'), findsOneWidget);
    // The pull request's comment, in Activity.
    await tester.tap(find.text('Overview'));
    await tester.pumpAndSettle();
    final comment = _box('Leave a comment');
    await tester.ensureVisible(comment);
    await tester.enterText(comment, 'Ready when CI is.');
    await _lookAtChat(tester, d);
    expect(_box('Ready when CI is.'), findsOneWidget);
    // The review's text: kept by Cancel, gone once submitted.
    final review = find.textContaining(
      RegExp(r'^Submit review( \(\d+\))?$'),
      skipOffstage: false,
    );
    await tester.ensureVisible(review);
    await tester.pumpAndSettle();
    await tester.tap(review);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Close.');
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    await _lookAtChat(tester, d);
    await tester.ensureVisible(review);
    await tester.pumpAndSettle();
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(_box('Close.'), findsOneWidget);
    await tester.tap(_inDialog('Submit review'));
    await tester.pumpAndSettle();
    expect(
      fake.calls.whereType<SubmitGitHubReviewRequest>().single.body,
      'Close.',
    );
    expect(commentDraft(githubDraft(pull().item.ref, 'review')), isEmpty);
    expect(fake.calls.whereType<AddGitHubCommentRequest>(), isEmpty);
    await closeView(tester, d);
  });

  testWidgets('a review being submitted stays open through Esc, and its '
      'inline comments go once sent', (tester) async {
    final hold = Completer<void>();
    final (fake, d) = await _files(
      tester,
      more: (input) => input is SubmitGitHubReviewRequest
          ? hold.future.then((_) => SubmitGitHubReviewResponse())
          : null,
    );
    tester.widget<DiffBox>(find.byType(DiffBox)).onLines!(
      const LineSelection(side: PaneSide.neu, anchor: 2, focus: 3),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Call it Minus?');
    await _post(tester);
    final ref = pull().item.ref;
    expect(reviewDrafts(ref), hasLength(1));
    // The head's, or the slim bar's once the head has scrolled away.
    final review = find.text('Submit review (1)', skipOffstage: false).last;
    await tester.ensureVisible(review);
    await tester.pumpAndSettle();
    await tester.tap(review);
    await tester.pumpAndSettle();
    await tester.tap(_inDialog('Submit review'));
    await tester.pump();
    // Esc while it's sent: the dialog stays, saying so.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Submitting…'), findsOneWidget);
    hold.complete();
    await tester.pumpAndSettle();
    expect(find.text('Submitting…'), findsNothing);
    expect(
      fake.calls.whereType<SubmitGitHubReviewRequest>().single.drafts,
      hasLength(1),
    );
    expect(reviewDrafts(ref), isEmpty, reason: 'sent, so not sent again');
    await closeView(tester, d);
  });

  testWidgets('Submit review keeps its width while it reads Submitting…, '
      'so Cancel beside it stays put', (tester) async {
    final hold = Completer<void>();
    final (_, d) = await _files(
      tester,
      more: (input) => input is SubmitGitHubReviewRequest
          ? hold.future.then((_) => SubmitGitHubReviewResponse())
          : null,
    );
    tester.widget<DiffBox>(find.byType(DiffBox)).onLines!(
      const LineSelection(side: PaneSide.neu, anchor: 2, focus: 3),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Call it Minus?');
    await _post(tester);
    final review = find.text('Submit review (1)', skipOffstage: false).last;
    await tester.ensureVisible(review);
    await tester.pumpAndSettle();
    await tester.tap(review);
    await tester.pumpAndSettle();
    Finder button(String label) => find.descendant(
      of: find.byType(Dialog),
      matching: buttonLabeled(label),
    );
    final rest = tester.getRect(button('Submit review'));
    final cancel = tester.getRect(button('Cancel'));
    await render(tester, find.byType(Dialog), 'busy_submit_review_idle');
    await tester.tap(button('Submit review'));
    await tester.pump();
    expect(tester.getRect(button('Submitting…')), rest);
    await render(tester, find.byType(Dialog), 'busy_submit_review_busy');
    expect(tester.getRect(button('Cancel')), cancel);
    hold.complete();
    await tester.pumpAndSettle();
    await closeView(tester, d);
  });

  testWidgets('my own pull request is only commented on: GitHub refuses '
      'the rest', (tester) async {
    for (final (author, offered) in [('afrase', false), ('octo', true)]) {
      final (_, d) = await _files(
        tester,
        more: (input) => input is GetGitHubPullRequest
            ? GetGitHubPullResponse(pull: pull()..item.author = author)
            : null,
      );
      await _openReview(tester);
      await render(tester, find.byType(MaterialApp), 'review_by_$author');
      expect(find.text('Approve'), offered ? findsOneWidget : findsNothing);
      expect(
        find.text('Request changes'),
        offered ? findsOneWidget : findsNothing,
      );
      await closeView(tester, d);
    }
  });

  testWidgets('who I am is asked as Review… opens: a token changed while '
      'the pull request shows is another account', (tester) async {
    final (fake, d) = await _files(
      tester,
      more: (input) => input is GetGitHubPullRequest
          ? GetGitHubPullResponse(pull: pull()..item.author = 'afrase')
          : null,
    );
    await _openReview(tester);
    expect(find.text('Approve'), findsNothing, reason: 'my own');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    // Settings lists the hosts again after the token changed.
    fake.on(
      (input) => input is ListGitHubHostsRequest
          ? ListGitHubHostsResponse(
              hosts: [GitHubHost(host: 'github.com', login: 'other')],
            )
          : null,
    );
    await GitHubHosts.of(d).load();
    await _openReview(tester);
    expect(find.text('Approve'), findsOneWidget);
    expect(find.text('Request changes'), findsOneWidget);
    await closeView(tester, d);
  });
}

/// Opens the review dialog from the pull request's head.
Future<void> _openReview(WidgetTester tester) async {
  // The head's, or the slim bar's once the head has scrolled away.
  final review = find.text('Submit review', skipOffstage: false).last;
  await tester.ensureVisible(review);
  await tester.pumpAndSettle();
  await tester.tap(review);
  await tester.pumpAndSettle();
  expect(_inDialog('Submit review'), findsOneWidget);
}

/// [text] in the open dialog (the head has a Submit review of its own).
Finder _inDialog(String text) =>
    find.descendant(of: find.byType(Dialog), matching: find.text(text));
