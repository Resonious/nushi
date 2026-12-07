import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/changes_bar.dart';
import 'package:nushi/changes/changes_span.dart';
import 'package:nushi/changes/changes_view.dart';
import 'package:nushi/changes/push_button.dart';
import 'package:nushi/changes/review.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/chat_header.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/spinner.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';
import 'panes_app.dart';

// The Changes bar with Push fits at every width a window has: in a bar too
// short for Push's label, Push is its icon alone, and nothing overflows,
// with or without the related worktrees' menu and Send to agent.

/// The chat's folder: on a branch with commits the remote lacks, so Push
/// has its widest label, and a diff of a few files.
Object? _changes(Object input) => switch (input) {
  GetFolderStatusRequest() => GetFolderStatusResponse(
    git: true,
    branch: 'fix-login',
    defaultBase: 'main',
    unpushed: 12,
  ),
  ListCommitsRequest() => ListCommitsResponse(),
  GetDiffRequest() => GetDiffResponse(
    files: [
      for (final name in ['auth/redirect.go', 'auth/session.go'])
        FileChange(
          path: name,
          status: 'modified',
          oldText: 'a\nb\n',
          newText: 'a\nc\n',
          added: 1234,
          removed: 567,
        ),
    ],
  ),
  _ => null,
};

/// A chat whose bar has every part ([full]): the related worktrees' menu
/// on a long-named one, Send to agent with a side chat's ▾; else none.
ChatState _chat(String id, {required bool full}) {
  final chat = ChatState(id, '/x');
  if (!full) return chat;
  chat.side.value = ChatState('$id-side', '/x');
  chat.related.take([
    RelatedWorktree(
      path: '/x/.claude/worktrees/a',
      branch: 'worktree-agent-a91f3c2e7d0b',
      lastHead: 'c' * 40,
      state: 'present',
    ),
  ]);
  addTearDown(() => setComments(id, []));
  setComments(id, [
    for (var i = 0; i < 12; i++)
      ReviewComment(
        id: '$i',
        where: 'uncommitted',
        path: 'a.go',
        old: false,
        start: 1,
        end: 1,
        quote: 'a',
        text: 'Why?',
      ),
  ]);
  return chat;
}

/// [chat]'s bar, [width] wide, Changed when [behind], its spinner when
/// [stale], Push on 123 commits pushing with [onPush].
Widget _bar(
  ChatState chat,
  double width, {
  bool behind = false,
  bool stale = false,
  GetFolderStatusResponse? status,
  Future<void> Function()? onPush,
}) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(
    width: width,
    child: Builder(
      builder: (context) => ColoredBox(
        color: NushiTheme.of(context).t.base,
        child: ChangesBar(
          chat: chat,
          scopes: Scope.values,
          scope: Scope.branch,
          files: [
            for (var i = 0; i < 12; i++)
              FileChange(path: '$i.go', added: 1234, removed: 567),
          ],
          stale: stale,
          behind: behind,
          reloading: false,
          onAgain: () {},
          push: ({required short, required bare}) => PushButton(
            status:
                status ??
                GetFolderStatusResponse(
                  git: true,
                  branch: 'fix-login',
                  unpushed: 123,
                ),
            onPush: onPush ?? () async {},
            short: short,
            bare: bare,
          ),
        ),
      ),
    ),
  ),
);

void main() {
  setUpAll(loadFonts);

  // Every part at once, from narrower than the narrowest window's bar
  // (377: 620 wide with the sidebar).
  testWidgets('the bar fits with every part at every width', (tester) async {
    viewport(tester, const Size(1100, 200));
    final chat = _chat('f', full: true);
    for (var w = 360.0; w <= 1100; w += 10) {
      await tester.pumpWidget(themed(_bar(chat, w, behind: true, stale: true)));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '$w wide');
      expect(
        tester.getTopRight(find.byTooltip('Reload')).dx,
        lessThanOrEqualTo(w),
        reason: '$w wide',
      );
    }
  });

  // Bare, Push keeps its square as it's pressed, pushes and fails, and
  // says what its label would under the pointer.
  testWidgets('bare, Push is one square in every state', (tester) async {
    viewport(tester, const Size(1100, 200));
    final hold = Completer<void>();
    var fail = false;
    await tester.pumpWidget(
      themed(
        _bar(
          _chat('p', full: false),
          380,
          onPush: () async {
            if (fail) {
              throw ConnectException(Code.failedPrecondition, 'git push: no');
            }
            await hold.future;
          },
        ),
      ),
    );
    final push = find.byKey(const ValueKey('push'));
    Button button() => tester.widget<Button>(push);
    expect(button().label, isEmpty);
    expect(button().icon, Icons.arrow_upward);
    expect(button().tooltip, startsWith('Push (123)\n\n'));
    final at = tester.getRect(push);
    expect(at.width, at.height);
    await tester.tap(push);
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.descendant(of: push, matching: find.byType(Spinner)),
      findsOne,
      reason: 'pushing',
    );
    expect(tester.getRect(push), at);
    hold.complete();
    await tester.pumpAndSettle();
    fail = true;
    await tester.tap(push);
    await tester.pumpAndSettle();
    expect(button().kind, ButtonKind.danger);
    expect(button().icon, Icons.error_outline);
    expect(button().tooltip, startsWith('Push failed\n\ngit push: no'));
    expect(tester.getRect(push), at, reason: 'failed');
  });

  // The bar narrow (the narrowest window's, and a little wider) and wide,
  // Push ahead, pushing, failed and with nothing to push, alone and beside
  // every part.
  for (final b in renderThemes) {
    renderTest('the bar narrow and wide, ${b.name}', (tester) async {
      for (final (name, widths) in [
        ('narrow', [377.0, 480.0]),
        ('wide', [720.0, 1100.0]),
      ]) {
        viewport(tester, Size(widths.last, 900), brightness: b);
        final hold = Completer<void>();
        final rows = [
          for (final w in widths)
            for (final full in [false, true])
              for (final state in ['ahead', 'pushing', 'failed', 'nothing'])
                (w, full, state),
        ];
        await tester.pumpWidget(
          themed(
            tokens: b == Brightness.dark ? Tokens.dark : Tokens.light,
            Column(
              key: const ValueKey('bars'),
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, (w, full, state)) in rows.indexed)
                  _bar(
                    _chat('$name$i', full: full),
                    w,
                    behind: full,
                    status: state == 'nothing'
                        ? GetFolderStatusResponse(git: true, branch: 'b')
                        : null,
                    onPush: () => state == 'failed'
                        ? throw ConnectException(
                            Code.failedPrecondition,
                            'git push: pre-push hook declined',
                          )
                        : hold.future,
                  ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        final push = find.byKey(const ValueKey('push'));
        // Pushing first: a failure's toast lies over the rows at the top.
        for (final pressed in ['pushing', 'failed']) {
          for (final (i, (_, _, state)) in rows.indexed) {
            if (state == pressed) await tester.tap(push.at(i));
          }
        }
        await tester.pump(const Duration(seconds: 1));
        await render(
          tester,
          find.byKey(const ValueKey('bars')),
          'changes-bar-fit-$name-${b.name}',
        );
        hold.complete();
        await tester.pumpAndSettle();
      }
    });
  }

  for (final sidebar in [true, false]) {
    for (final menu in [false, true]) {
      for (final send in [false, true]) {
        testWidgets('the bar fits from the narrowest window: sidebar '
            '$sidebar, menu $menu, send $send', (tester) async {
          final (d, fake) = await panesApp(
            tester,
            width: 1700,
            height: 800,
            sidebar: sidebar,
            details: false,
          );
          fake.on(_changes);
          await tester.tap(
            find.descendant(
              of: find.byType(ChatHeader),
              matching: find.text('Changes'),
            ),
          );
          await tester.pumpAndSettle();
          final chat = tester
              .widget<ChangesView>(find.byType(ChangesView))
              .chat;
          if (menu) {
            chat.related.take([
              RelatedWorktree(
                path: '/x/.claude/worktrees/a',
                branch: 'worktree-agent-a91f3c2e7d0b',
                lastHead: 'c' * 40,
                state: 'present',
              ),
            ]);
          }
          // On a file the diff doesn't show: the bar is what's tried here,
          // not a comment's card in the narrowest diff.
          if (send) {
            addTearDown(() => setComments(chat.id, []));
            setComments(chat.id, [
              for (final i in [1, 2])
                ReviewComment(
                  id: '$i',
                  where: 'uncommitted',
                  path: 'docs/notes.md',
                  old: false,
                  start: 2,
                  end: 2,
                  quote: 'c',
                  text: 'Why?',
                ),
            ]);
          }
          await tester.pumpAndSettle();
          for (var w = 400.0; w <= 900; w += 20) {
            viewport(tester, Size(w, 800));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: '$w wide');
            final bar = tester.getRect(find.byType(ChangesBar));
            final push = find.byKey(const ValueKey('push'));
            expect(push, findsOne, reason: '$w wide');
            // Reload last, at the bar's end, and Push before it.
            final reload = tester.getRect(find.byTooltip('Reload'));
            expect(reload.right, lessThanOrEqualTo(bar.right), reason: '$w');
            expect(
              tester.getRect(push).right,
              lessThan(reload.left),
              reason: '$w wide',
            );
            // Its icon alone in the narrowest window, its label from 900.
            final label = tester.widget<Button>(push).label;
            if (w == 400) expect(label, isEmpty, reason: '$w wide');
            if (w == 900 && !sidebar) expect(label, isNotEmpty);
            expect(
              find.textContaining('Send'),
              send ? findsWidgets : findsNothing,
              reason: '$w wide',
            );
          }
          await closeView(tester, d);
        }, variant: onMac);
      }
    }
  }
}
