import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/commit_box.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/details_panel.dart';
import 'package:nushi/chats/panel_widgets.dart';
import 'package:nushi/chats/status.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/motion/drawn.dart';
import 'package:nushi/settings/settings.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// A worktree the chat's own agent made with git worktree add (ADR 0081's
// amendment of 2026-11-30): its record's call is that command, which no
// subagent or run works under. Its row in the Worktrees widget is a
// subagent's row with its call not loaded: its branch, its mark's place
// kept and empty, its work, its end; and it is in Changes' menu as the
// others are, read-only. Made-up worktrees and commands.

const _repo = '/Users/me/acme';

RelatedWorktree _worktree(String branch, String call) => RelatedWorktree(
  path: '$_repo/.claude/worktrees/$branch',
  branch: branch,
  baseCommit: 'b' * 40,
  lastHead: 'c' * 40,
  callId: call,
  state: 'present',
);

/// The subagent's worktree, and the one the chat's own agent made.
final RelatedWorktree _docs = _worktree('docs-pass', 'a');
final RelatedWorktree _own = _worktree('report-export', 'own1');

/// A subagent's Agent call, running.
final Item _subagent = Item(
  id: 'a',
  kind: ItemKind.ITEM_KIND_TOOL_CALL,
  agent: 'general-purpose',
  title: 'Write the docs',
  status: 'in_progress',
  subagent: Subagent(state: 'running'),
);

/// The chat's own agent's command that made [_own], running or done.
Item _command({bool running = false}) => Item(
  id: 'own1',
  kind: ItemKind.ITEM_KIND_TOOL_CALL,
  toolKind: 'execute',
  tool: 'Bash',
  title:
      'git worktree add -b report-export .claude/worktrees/report-export main',
  status: running ? 'in_progress' : 'completed',
);

/// The app at [size] on a chat whose transcript is [items] and whose
/// related worktrees are [list], the details panel shown and its widgets
/// open.
Future<Daemon> _app(
  WidgetTester tester,
  List<Item> items,
  List<RelatedWorktree> list, {
  Size size = const Size(1700, 900),
  Brightness brightness = Brightness.dark,
}) async {
  showDetails.value = true;
  collapsedWidgets.value = {};
  widgetOrder.value = [];
  final fake =
      FakeDaemon([chat('c', 'claude', 'Export the reports', folder: _repo)])
        ..answer = (input) => switch (input) {
          GetChatRequest() => GetChatResponse(
            items: [
              userSays('u', 'Make a worktree for the export and work there.'),
              ...items,
            ],
          ),
          GetRelatedWorktreesRequest() => GetRelatedWorktreesResponse(
            worktrees: list,
          ),
          GetRelatedWorktreeStatsRequest(:final paths) =>
            GetRelatedWorktreeStatsResponse(
              stats: [
                for (final p in paths)
                  RelatedWorktreeStats(
                    path: p,
                    files: 3,
                    added: 42,
                    removed: 7,
                    ahead: 2,
                  ),
              ],
            ),
          GetFolderStatusRequest() => GetFolderStatusResponse(
            git: true,
            branch: 'main',
            defaultBase: 'main',
            ahead: 1,
          ),
          ListCommitsRequest() => ListCommitsResponse(
            commits: [
              Commit(hash: 'c' * 40, short: 'ccccccc', subject: 'Export'),
            ],
          ),
          GetDiffRequest() => GetDiffResponse(
            files: [
              FileChange(
                path: 'reports/export.go',
                oldText: 'package reports\n',
                newText: 'package reports\n\n// Export writes a report.\n',
                added: 2,
                status: 'modified',
              ),
            ],
          ),
          _ => null,
        };
  return await openApp(tester, fake, size: size, brightness: brightness);
}

/// The Worktrees widget on screen.
Finder get _widget => find.ancestor(
  of: find.text('Worktrees'),
  matching: find.byType(PanelWidget),
);

/// [branch]'s row in the widget.
Finder _row(String branch) => find
    .ancestor(
      of: find.descendant(of: _widget, matching: find.text(branch)),
      matching: find.byType(Column),
    )
    .first;

void main() {
  setUpAll(loadFonts);

  testWidgets("its row has no subagent's dot, check or name, running or "
      "done: its mark's place empty, as wide as a subagent's row, and "
      'the path alone', (tester) async {
    for (final running in [true, false]) {
      final d = await _app(
        tester,
        [_subagent, _command(running: running)],
        [_docs, _own],
      );
      final row = _row('report-export');
      expect(
        find.descendant(of: row, matching: find.byType(RunningDot)),
        findsNothing,
      );
      expect(
        tester
            .widget<TaskMark>(
              find.descendant(of: row, matching: find.byType(TaskMark)),
            )
            .state,
        '',
      );
      expect(
        find.descendant(of: row, matching: find.text('Write the docs')),
        findsNothing,
      );
      expect(find.byTooltip(_own.path), findsOne);
      double width(String branch) => tester
          .getSize(find.descendant(of: _widget, matching: find.text(branch)))
          .width;
      expect(width('report-export'), width('docs-pass'));
      // Its work, as any row's.
      expect(
        find.descendant(
          of: row,
          matching: find.textContaining('3 files', findRichText: true),
        ),
        findsOne,
      );
      await closeView(tester, d);
    }
  }, variant: onMac);

  testWidgets("Changes' menu has it, and it reads there, with no staging or "
      'commit, and nothing offers to move the chat there', (tester) async {
    final d = await _app(tester, [_subagent, _command()], [_docs, _own]);
    final chat = d.chats['c']!;
    chat.tab.value = ChatTab.changes;
    await tester.pumpAndSettle();
    await tester.tap(find.text("Chat's folder"));
    await tester.pumpAndSettle();
    expect(find.text('report-export'), findsWidgets);
    await tester.tap(find.text('report-export').last);
    await tester.pumpAndSettle();
    expect(chat.related.shown, _own.path);
    expect(find.byType(CommitBox), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.textContaining('Move'), findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  // The widget with a subagent's running row and the chat's own agent's.
  for (final brightness in Brightness.values) {
    testWidgets("golden: a subagent's row and the chat's own agent's, "
        '${brightness.name}', (tester) async {
      final d = await _app(
        tester,
        [_subagent, _command()],
        [_docs, _own],
        brightness: brightness,
      );
      await expectLater(
        _widget,
        matchesGoldenFile(
          'goldens/worktrees_widget_own_${brightness.name}.png',
        ),
      );
      await closeView(tester, d);
    }, variant: onMac);
  }

  // The window about 1700 wide, where the panel shows, and 720, where it
  // can't (ADR 0123): the chat, Changes' menu open, and the worktree in
  // Changes. "before" is the same chat as the daemon sent it before the
  // chat's own agent's worktrees counted: the subagent's alone.
  for (final width in [1700.0, 720.0]) {
    for (final brightness in renderThemes) {
      for (final (look, list) in [
        ('before', [_docs]),
        ('after', [_docs, _own]),
      ]) {
        final name = 'own_worktree_${width.toInt()}_${brightness.name}_$look';
        renderTest(name, (tester) async {
          final d = await _app(
            tester,
            [_subagent, _command()],
            list,
            size: Size(width, 900),
            brightness: brightness,
          );
          final shown = width >= 1080;
          expect(find.byType(DetailsPanel), shown ? findsOne : findsNothing);
          expectTextInside(tester, width);
          await render(tester, find.byType(NushiApp), '${name}_chat');
          final chat = d.chats['c']!;
          chat.tab.value = ChatTab.changes;
          await tester.pumpAndSettle();
          await tester.tap(find.text("Chat's folder"));
          await tester.pumpAndSettle();
          await render(tester, find.byType(NushiApp), '${name}_menu');
          await tester.tap(find.text(list.last.branch).last);
          await tester.pumpAndSettle();
          expect(find.byType(MenuField), findsWidgets);
          expectTextInside(tester, width);
          await render(tester, find.byType(NushiApp), '${name}_changes');
          await closeView(tester, d);
        }, variant: onMac);
      }
    }
  }
}
