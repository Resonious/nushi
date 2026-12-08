// An issue's comments show their reactions as a pull request's do, and
// a pill or the picker reacts on GitHub the same way; the issue's own
// description shows its reactions read-only, as words with no pill, so
// nothing there looks pressable (#88).

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/github_issue.dart';
import 'package:nushi/github/pulls/pull_reactions.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'github_fixture.dart';
import 'harness.dart';

GitHubReaction _r(String kind, int n, {bool mine = false}) =>
    GitHubReaction(content: kind, count: n, mine: mine);

/// An issue with one comment, its reactions and the description's kept
/// as GitHub would.
GitHubIssue _issue() => GitHubIssue(
  item: item(2, 'Add a Mul function', pull: false),
  body: 'We need `Mul(a, b int) int` beside `Add`.',
  reactions: [_r('heart', 3, mine: true), _r('rocket', 1)],
  conversation: [
    GitHubComment(
      id: 'IC_lena',
      author: 'lena',
      body: 'Overflow should wrap, as Add does.',
      createdMs: msAgo(const Duration(minutes: 20)),
      reactions: [_r('thumbs_up', 2, mine: true), _r('eyes', 1)],
    ),
  ],
);

void main() {
  setUpAll(loadFonts);

  for (final b in renderThemes) {
    testWidgets('a comment shows its reactions; a pill takes mine away, '
        'the picker adds one, ${b.name}', (tester) async {
      final issue = _issue();
      final (fake, d) = await openView(
        tester,
        size: const Size(1700, 900),
        tokens: b == Brightness.dark ? Tokens.dark : Tokens.light,
        more: (input) => switch (input) {
          GetGitHubIssueRequest() => GetGitHubIssueResponse(issue: issue),
          ReactGitHubRequest() => () {
            final c = issue.conversation.single;
            final now = toggled(c.reactions, input.content);
            c.reactions
              ..clear()
              ..addAll(now);
            return ReactGitHubResponse();
          }(),
          _ => null,
        },
      );
      await tester.tap(find.text('Add a Mul function'));
      await tester.pumpAndSettle();
      final pane = find.byType(GitHubIssuePane);
      final lena = find.descendant(
        of: pane,
        matching: find.byWidgetPredicate(
          (w) => w is Reactions && w.subject == 'IC_lena',
        ),
      );
      expect(lena, findsOneWidget);
      // The description's, read-only: no smiley and nothing pressable,
      // so no pill that looks like the comment's.
      final own = find.descendant(
        of: pane,
        matching: find.byWidgetPredicate(
          (w) => w is Reactions && w.subject == 'I_2' && w.reacting == null,
        ),
      );
      expect(own, findsOneWidget);
      expect(
        find.descendant(of: own, matching: find.byTooltip('Add reaction')),
        findsNothing,
      );
      expect(
        find.descendant(of: own, matching: find.byType(Pressable)),
        findsNothing,
      );
      expect(
        find.descendant(of: lena, matching: find.byType(Pressable)),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: own,
          matching: find.byTooltip('You and 2 others reacted with heart'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: own,
          matching: find.byTooltip('1 reacted with rocket'),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('You and 1 other reacted with +1'), findsOneWidget);
      expect(find.byTooltip('1 reacted with eyes'), findsOneWidget);
      await render(
        tester,
        find.byType(MaterialApp),
        'issue_reactions_${b.name}',
      );

      // A click on the description's words writes nothing and changes
      // nothing.
      await tester.tap(find.byTooltip('You and 2 others reacted with heart'));
      await tester.pumpAndSettle();
      expect(fake.calls.whereType<ReactGitHubRequest>(), isEmpty);
      expect(
        find.byTooltip('You and 2 others reacted with heart'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('You and 1 other reacted with +1'));
      await tester.pumpAndSettle();
      final off = fake.calls.whereType<ReactGitHubRequest>().single;
      expect(
        (off.host, off.subject, off.content, off.remove),
        ('github.com', 'IC_lena', 'thumbs_up', true),
      );
      expect(find.byTooltip('1 reacted with +1'), findsOneWidget);

      await tester.tap(
        find.descendant(of: lena, matching: find.byTooltip('Add reaction')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('react heart')));
      await tester.pumpAndSettle();
      final on = fake.calls.whereType<ReactGitHubRequest>().last;
      expect((on.subject, on.content, on.remove), ('IC_lena', 'heart', false));
      expect(find.byTooltip('You reacted with heart'), findsOneWidget);
      await closeView(tester, d);
    }, variant: onMac);
  }

  testWidgets('a description no one reacted to shows no reactions, nor '
      'does one from a daemon that sends none', (tester) async {
    final issue = _issue()..reactions.clear();
    final (_, d) = await openView(
      tester,
      size: const Size(1700, 900),
      more: (input) => input is GetGitHubIssueRequest
          ? GetGitHubIssueResponse(issue: issue)
          : null,
    );
    await tester.tap(find.text('Add a Mul function'));
    await tester.pumpAndSettle();
    final all = find.descendant(
      of: find.byType(GitHubIssuePane),
      matching: find.byType(Reactions),
    );
    // Only the comment's, with its smiley.
    expect(all, findsOneWidget);
    expect(tester.widget<Reactions>(all).subject, 'IC_lena');
    await closeView(tester, d);
  }, variant: onMac);

  renderTest('renders: the reactions in a narrow window', (tester) async {
    for (final b in Brightness.values) {
      final (_, d) = await openView(
        tester,
        size: const Size(720, 900),
        tokens: b == Brightness.dark ? Tokens.dark : Tokens.light,
        more: (input) => input is GetGitHubIssueRequest
            ? GetGitHubIssueResponse(issue: _issue())
            : null,
      );
      await tester.tap(find.text('Add a Mul function'));
      await tester.pumpAndSettle();
      await render(
        tester,
        find.byType(MaterialApp),
        'issue_reactions_720_${b.name}',
      );
      await closeView(tester, d);
    }
  }, variant: onMac);
}
