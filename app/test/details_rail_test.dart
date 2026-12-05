import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/artifacts_widget.dart';
import 'package:nushi/chats/chat_files.dart' show fileChanged;
import 'package:nushi/chats/context_report.dart';
import 'package:nushi/chats/details_panel.dart';
import 'package:nushi/chats/panel_widgets.dart';
import 'package:nushi/controls/controls.dart' show Button;
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/motion/spinner.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/tasks/background_tasks_widget.dart';
import 'package:nushi/text/clock.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/window/panes.dart';

import 'details_rail_fixture.dart';
import 'fake_daemon.dart';
import 'github_fixture.dart' show pull, testRepo;
import 'harness.dart';

/// A chat on a branch with changes and a pull request, in a folder with
/// MCP servers.
Object? _filled(Object input) => switch (input) {
  GetFolderStatusRequest() => GetFolderStatusResponse(
    git: true,
    branch: 'rail-cards',
    defaultBase: 'main',
    ahead: 2,
    files: 4,
    added: 120,
    removed: 31,
  ),
  FindChatPullRequest() => FindChatPullResponse(
    host: 'github.com',
    repo: testRepo,
    branch: 'rail-cards',
    pull: GitHubLink(
      host: 'github.com',
      repo: testRepo,
      number: 1,
      id: 'PR_1',
      pull: true,
    ),
  ),
  GetGitHubPullRequest() => GetGitHubPullResponse(pull: pull()),
  ListMcpServersRequest() => ListMcpServersResponse(
    servers: [
      McpServer(name: 'github', scope: 'user', state: 'connected'),
      McpServer(
        name: 'web',
        scope: 'project',
        state: 'connected',
        approved: true,
      ),
      McpServer(name: 'docs', scope: 'project', state: 'failed'),
    ],
  ),
  _ => null,
};

/// Where the card of the widget at [widget] is: what takes its pointer.
Rect _card(Element widget) {
  RenderBox? box;
  void visit(Element e) {
    if (box != null) return;
    if (e.widget is MouseRegion) {
      box = e.renderObject! as RenderBox;
    } else {
      e.visitChildren(visit);
    }
  }

  widget.visitChildren(visit);
  return box!.localToGlobal(Offset.zero) & box!.size;
}

void main() {
  setUpAll(loadFonts);

  test('how far from compacting: the free space, when a category is the '
      'buffer', () {
    expect(untilCompact(reportCategories), 421400);
    expect(untilCompact(reportCategories.take(9).toList()), isNull);
  });

  testWidgets('a full report: the line, a row per kind with its share, the '
      'deferred dimmed, the lists, and how far from compacting', (
    tester,
  ) async {
    final (d, fake) = await railApp(tester, context: fullContext);
    expect(inRail(find.text('55% used')), findsOne);
    expect(inRail(find.text('545.5k / 1M')), findsOne);
    // Largest first; the buffer and the free space last.
    double y(String s) => tester.getTopLeft(inRail(find.text(s)).first).dy;
    expect(y('Messages'), lessThan(y('System tools')));
    expect(y('System tools'), lessThan(y('Skills')));
    expect(y('Custom agents'), lessThan(y('Autocompact buffer')));
    expect(y('Autocompact buffer'), lessThan(y('Free space')));
    expect(inRail(find.text('51.0%')), findsOne);
    expect(inRail(find.text('—')), findsNWidgets(2)); // the deferred
    // The shares line up at the panel's right.
    final right = tester.getRect(inRail(find.text('51.0%'))).right;
    expect(tester.getRect(inRail(find.text('42.1%'))).right, right);
    expect(right, closeTo(1700 - NushiTheme.windowPad - 16, 1));
    // A list opens to its rows.
    expect(inRail(find.text('MCP tools (deferred)')), findsOne);
    expect(inRail(find.text('mcp__docs__read')), findsNothing);
    await tester.tap(inRail(find.text('MCP tools')));
    await tester.pumpAndSettle();
    expect(inRail(find.text('mcp__docs__read')), findsOne);
    expect(inRail(find.text('421.5k until auto-compact')), findsOne);
    // Compact (Claude's Compact session) sends /compact, as typed.
    await tester.tap(inRail(find.text('Compact')));
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<SendPromptRequest>().single.text, '/compact');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Compact is busy while /compact is sent, and a second press '
      'sends nothing more (ADR 0153)', (tester) async {
    final held = Completer<SendPromptResponse>();
    var sent = 0;
    final (d, _) = await railApp(
      tester,
      context: fullContext,
      also: (input) =>
          input is SendPromptRequest ? (++sent, held.future).$2 : null,
    );
    await tester.tap(inRail(find.text('Compact')));
    await tester.pump(Waits.loading);
    expect(
      find.descendant(
        of: inRail(find.widgetWithText(Button, 'Compact')),
        matching: find.byType(Spinner),
      ),
      findsOne,
    );
    await tester.tap(inRail(find.widgetWithText(Button, 'Compact')));
    await tester.pump();
    expect(sent, 1);
    held.complete(SendPromptResponse());
    await tester.pumpAndSettle();
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('the lists are what the daemon read, not parsed here: none '
      'from a daemon older than them, though the markdown has them', (
    tester,
  ) async {
    final (d, _) = await railApp(
      tester,
      context: GetContextUsageResponse(
        categories: reportCategories,
        markdown: reportMarkdown,
      ),
    );
    expect(inRail(find.text('Messages')), findsOne);
    expect(inRail(find.text('Custom agents')), findsOne); // the category
    expect(inRail(find.text('MCP tools')), findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('an agent that reports only a total: the line and the bar, '
      'and Compact, since it has a compact command', (tester) async {
    final (d, fake) = await railApp(tester);
    expect(inRail(find.text('55% used')), findsOne);
    expect(inRail(find.text('545.5k / 1M')), findsOne);
    expect(inRail(find.text('Messages')), findsNothing);
    expect(inRail(find.textContaining('until auto-compact')), findsNothing);
    expect(inRail(find.textContaining('fills it')), findsNothing);
    // At the widget's right, as beside "until auto-compact".
    final compact = inRail(find.text('Compact'));
    expect(compact, findsOne);
    expect(
      tester
          .getRect(find.ancestor(of: compact, matching: find.byType(Button)))
          .right,
      closeTo(1700 - NushiTheme.windowPad - 16, 1),
    );
    await tester.tap(compact);
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<SendPromptRequest>().single.text, '/compact');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a busy chat keeps Compact where it was, disabled', (
    tester,
  ) async {
    final (d, _) = await railApp(tester, busy: true);
    final compact = inRail(find.text('Compact'));
    expect(compact, findsOne);
    final button = find.ancestor(of: compact, matching: find.byType(Button));
    expect(tester.widget<Button>(button).onPressed, isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('nothing reported: one line', (tester) async {
    final (d, _) = await railApp(tester, usage: Usage());
    expect(inRail(find.text('Not reported yet')), findsOne);
    expect(inRail(find.byType(ContextReport)), findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('background tasks: the running ones, the finished folded', (
    tester,
  ) async {
    final (d, _) = await railApp(tester, context: fullContext);
    expect(
      inRail(find.text('Review the rail against the screenshot')),
      findsOne,
    );
    expect(inRail(find.text('make check-app')), findsOne);
    expect(inRail(find.byTooltip('Stop')), findsNWidgets(2));
    expect(inRail(find.text('Find every PanelWidget')), findsNothing);
    await tester.tap(inRail(find.text('3 finished')));
    await tester.pumpAndSettle();
    expect(inRail(find.text('Find every PanelWidget')), findsOne);
    expect(inRail(find.text('make golden-diff')), findsOne);
    expect(inRail(find.text('1m 00s')), findsOne); // s3's
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('artifacts: five, their kind on the right, then Show more', (
    tester,
  ) async {
    // The made-up files are on no disk: each changed a minute ago, so none
    // is a "Gone" row in its kind's place.
    final was = fileChanged;
    fileChanged = (_) => clock().subtract(const Duration(minutes: 1));
    addTearDown(() => fileChanged = was);
    final (d, _) = await railApp(
      tester,
      size: const Size(1700, 1400),
      context: fullContext,
    );
    final rows = find.byType(FileRows);
    Finder inRows(Finder f) => find.descendant(of: rows, matching: f);
    expect(inRows(find.text('sizes.csv')), findsOne); // the newest first
    expect(inRows(find.text('CSV')), findsOne);
    expect(inRows(find.text('0092-the-details-rail.md')), findsNothing);
    expect(inRows(find.byIcon(Icons.image_outlined)), findsOne);
    await tester.tap(inRows(find.text('Show more')));
    await tester.pumpAndSettle();
    expect(inRows(find.text('0092-the-details-rail.md')), findsOne);
    await tester.tap(inRows(find.text('Show less')));
    await tester.pumpAndSettle();
    expect(inRows(find.text('0092-the-details-rail.md')), findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('one width at every size it shows at, and no edge to drag', (
    tester,
  ) async {
    for (final width in [1000.0, 1400.0, 2400.0]) {
      final (d, _) = await railApp(tester, size: Size(width, 900));
      expect(tester.getRect(railPanel).width, DetailsPanel.width);
      expect(tester.getRect(railPanel).right, width - NushiTheme.windowPad);
      expect(
        find.ancestor(of: railPanel, matching: find.byType(Resizable)),
        findsNothing,
      );
      // A drag from its left edge moves nothing.
      final left = tester.getRect(railPanel).left;
      await tester.dragFrom(Offset(left + 1, 400), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(tester.getRect(railPanel).left, left);
      await closeView(tester, d);
    }
  }, variant: onMac);

  testWidgets("an older app's dragged width is dropped", (tester) async {
    paneWidths.value = {'details': 400, 'preview': 600};
    final (d, _) = await railApp(tester);
    expect(tester.getRect(railPanel).width, DetailsPanel.width);
    await closeView(tester, d);
  }, variant: onMac);

  for (final (name, brightness) in [
    ('dark', Brightness.dark),
    ('light', Brightness.light),
  ]) {
    for (final width in [1700.0, 1180.0, 720.0]) {
      if (!lightCopy(brightness)) {
        testWidgets('render: a busy chat, ${width.toInt()} wide, $name', (
          tester,
        ) async {
          final (d, _) = await railApp(
            tester,
            size: Size(width, 1000),
            brightness: brightness,
            context: fullContext,
          );
          expectTextInside(tester, width);
          await render(
            tester,
            find.byType(NushiApp),
            'details_rail_${width.toInt()}_$name',
          );
          await closeView(tester, d);
        }, variant: onMac);
      }
    }

    testWidgets('golden: the panel, a busy chat, $name', (tester) async {
      final (d, _) = await railApp(
        tester,
        size: const Size(1400, 1000),
        brightness: brightness,
        context: fullContext,
      );
      await tester.tap(inRail(find.text('3 finished')));
      await tester.pumpAndSettle();
      await expectLater(
        railPanel,
        matchesGoldenFile('goldens/details_rail_$name.png'),
      );
      await closeView(tester, d);
    }, variant: onMac);
  }

  // The Context widget of an agent that has a compact command and reports
  // only a total (no categories, so no "until auto-compact"), idle and
  // busy (Compact disabled), to look at. Under 1000 wide the details hide,
  // so 1000 is the narrowest it shows.
  for (final (name, brightness) in [
    ('dark', Brightness.dark),
    if (rendering) ('light', Brightness.light),
  ]) {
    for (final (width, busy) in [
      (1700.0, false),
      (1000.0, false),
      (1700.0, true),
      (1000.0, true),
    ]) {
      final state = busy ? '_busy' : '';
      testWidgets('render: Context, a total and a compact command$state, '
          '${width.toInt()} wide, $name', (tester) async {
        final (d, _) = await railApp(
          tester,
          size: Size(width, 1000),
          brightness: brightness,
          busy: busy,
        );
        expectTextInside(tester, width);
        await render(
          tester,
          find.byType(NushiApp),
          'context_total${state}_${width.toInt()}_$name',
        );
        await closeView(tester, d);
      }, variant: onMac);
    }
  }

  // The Context widget with what /context says: the categories, the
  // buffer, and its lists opened, to look at. Under 1000 wide the details
  // hide, so 1000 is the narrowest it shows.
  for (final (name, brightness) in [
    ('dark', Brightness.dark),
    if (rendering) ('light', Brightness.light),
  ]) {
    for (final width in [1700.0, 1000.0]) {
      testWidgets('render: Context, categories, a buffer and the lists, '
          '${width.toInt()} wide, $name', (tester) async {
        final (d, _) = await railApp(
          tester,
          size: Size(width, 1300),
          brightness: brightness,
          context: fullContext,
        );
        await tester.tap(inRail(find.text('MCP tools')));
        await tester.pumpAndSettle();
        await tester.tap(inRail(find.text('Custom agents')).last);
        await tester.pumpAndSettle();
        expect(inRail(find.text('explorer')), findsOne);
        expectTextInside(tester, width);
        await render(
          tester,
          find.byType(NushiApp),
          'context_lists_${width.toInt()}_$name',
        );
        await closeView(tester, d);
      }, variant: onMac);
    }
  }

  for (final (name, brightness) in [
    ('dark', Brightness.dark),
    ('light', Brightness.light),
  ]) {
    testWidgets('golden: Context, a total and Compact, $name', (tester) async {
      final (d, _) = await railApp(
        tester,
        size: const Size(1400, 1000),
        brightness: brightness,
      );
      await expectLater(
        find
            .ancestor(
              of: inRail(find.text('55% used')),
              matching: find.byType(PanelWidget),
            )
            .first,
        matchesGoldenFile('goldens/context_total_$name.png'),
      );
      await closeView(tester, d);
    }, variant: onMac);
  }

  // Every widget with something in it (a branch with changes, a pull
  // request, MCP servers with their switches), each a card (ADR 0111): no
  // card inside a card, no text past a card's edge, the cards 8 in from
  // the column's sides and 8 apart.
  for (final (name, brightness) in [
    ('dark', Brightness.dark),
    if (rendering) ('light', Brightness.light),
  ]) {
    for (final (w, size) in [
      ('1700', const Size(1700, 1000)),
      ('1700_tall', const Size(1700, 1900)),
      ('720', const Size(720, 1000)),
    ]) {
      testWidgets('render: every widget filled, $w, $name', (tester) async {
        final (d, _) = await railApp(
          tester,
          size: size,
          brightness: brightness,
          context: fullContext,
          also: _filled,
          mcp: true,
        );
        expectTextInside(tester, size.width);
        if (size.width < 1000) {
          // Too narrow for the details: they hide, as before.
          expect(railPanel, findsNothing);
        } else {
          final panel = tester.getRect(railPanel);
          // Those under the window's foot too: every one is built.
          final cards = [
            for (final e
                in find.byType(PanelWidget, skipOffstage: false).evaluate())
              _card(e),
          ];
          expect(cards.length, greaterThanOrEqualTo(7));
          expect(cards.first.top, panel.top + PanelType.inset);
          for (final (i, card) in cards.indexed) {
            expect(card.left, panel.left + PanelType.inset);
            expect(card.right, panel.right - PanelType.inset);
            if (i > 0) expect(card.top, cards[i - 1].bottom + PanelType.inset);
          }
          for (final title in ['Pull request', 'MCP', 'Artifacts', 'github']) {
            expect(
              find.descendant(
                of: railPanel,
                matching: find.text(title, skipOffstage: false),
                skipOffstage: false,
              ),
              findsOne,
            );
          }
          // A card's text is where the flat widget's was: 16 in.
          expect(
            tester.getTopLeft(inRail(find.text('Environment'))).dx,
            panel.left + PanelType.side,
          );
        }
        await render(tester, find.byType(NushiApp), 'details_cards_${w}_$name');
        if (w == '1700') {
          // Scrolled, the pointer at its bar, which is then at its widest:
          // beside the cards, in their margin.
          final panel = tester.getRect(railPanel);
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.addPointer(location: panel.center);
          addTearDown(mouse.removePointer);
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: panel.center,
              scrollDelta: const Offset(0, 260),
            ),
          );
          await tester.pump();
          await mouse.moveTo(Offset(panel.right - 5, panel.center.dy));
          await tester.pump(const Duration(milliseconds: 300));
          await render(
            tester,
            find.byType(NushiApp),
            'details_cards_${w}_scrolled_$name',
          );
        }
        await closeView(tester, d);
      }, variant: onMac);
    }
  }

  // Every built-in theme, both ways: the panel only (the window's render
  // is above), to look at.
  for (final theme in builtInThemes) {
    for (final b in Brightness.values) {
      renderTest('render: the panel in ${theme.name}, ${b.name}', (
        tester,
      ) async {
        colorTheme.value = theme.id;
        final (d, _) = await railApp(
          tester,
          size: const Size(1200, 1000),
          brightness: b,
          context: fullContext,
        );
        await render(tester, railPanel, 'details_rail_${theme.id}_${b.name}');
        await closeView(tester, d);
      }, variant: onMac);
    }
  }

  testWidgets('MoreRows starts folded', (tester) async {
    await tester.pumpWidget(
      themed(const MoreRows('2 finished', [Text('a'), Text('b')], open: false)),
    );
    expect(find.text('a'), findsNothing);
  });
}
