import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/agents/agent_tabs.dart';
import 'package:nushi/agents/scope_bar.dart';
import 'package:nushi/controls/path_bar.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'scope_bar_fixture.dart';
import 'settings_harness.dart';

Finder get _search => find.ancestor(
  of: find.text('Search skills and plugins'),
  matching: find.byType(TextField),
);

/// The hairline under the block.
Finder get _hairline => find.descendant(
  of: find.byType(ScopeBar),
  matching: find.byType(ColoredBox),
);

void main() {
  setUpAll(loadFonts);

  testWidgets('Skills, wide: Refresh and New skill… on the title’s row; the '
      'tabs; the path bar two thirds of a row with the search, as high; a '
      'hairline under them', (tester) async {
    final d = await pumpSettingsApp(
      tester,
      scopeFake(),
      SettingsSection.skills,
    );
    final title = tester.getRect(find.text('Skills').last);
    for (final label in ['Refresh', 'New skill…']) {
      expect(
        tester.getCenter(buttonLabeled(label)).dy,
        moreOrLessEquals(title.center.dy, epsilon: 1),
      );
    }
    final tabs = tester.getRect(find.byType(AgentTabs));
    final bar = tester.getRect(find.byType(PathBar));
    final search = tester.getRect(_search);
    expect(tabs.top, greaterThan(title.bottom));
    expect(bar.top, greaterThan(tabs.bottom));
    expect(bar.left, tabs.left);
    expect(search.top, bar.top);
    expect(search.height, bar.height);
    final row = search.right - bar.left;
    expect(bar.width / row, moreOrLessEquals(2 / 3, epsilon: 0.03));
    final line = tester.getRect(_hairline);
    expect(line.height, 1);
    expect(line.top, greaterThan(bar.bottom));
    expect(line.width, row);
    d.dispose();
  }, variant: onMac);

  for (final width in [720.0, 640.0]) {
    testWidgets('Skills, ${width.toInt()} wide: the search under the path '
        'bar, as wide, nothing overflowing', (tester) async {
      final d = await pumpSettingsApp(
        tester,
        scopeFake(count: 12),
        SettingsSection.skills,
        size: Size(width, 900),
      );
      d.showSkills(longFolder);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expectTextInside(tester, width);
      final bar = tester.getRect(find.byType(PathBar));
      final search = tester.getRect(_search);
      expect(search.top, greaterThan(bar.bottom));
      expect(search.left, bar.left);
      expect(search.width, bar.width);
      final page = tester.getRect(find.byType(ScopeBar));
      expect(bar.width, page.width);
      expect(
        tester.getRect(find.byType(AgentTabs)).right,
        lessThanOrEqualTo(page.right),
      );
      expect(find.text(AgentTabs.moreLabel), findsOneWidget);
      // The folder's own name whole, the middle folders as "…".
      expect(find.text(longFolder.split('/').last), findsOneWidget);
      d.dispose();
    }, variant: onMac);
  }

  for (final count in [1, 3, 7]) {
    testWidgets('Skills with $count installed: their tabs only, no More', (
      tester,
    ) async {
      final d = await pumpSettingsApp(
        tester,
        scopeFake(count: count),
        SettingsSection.skills,
      );
      final marks = find.descendant(
        of: find.byType(AgentTabs),
        matching: find.byType(Pressable),
      );
      expect(marks, findsNWidgets(count));
      expect(find.text(AgentTabs.moreLabel), findsNothing);
      d.dispose();
    }, variant: onMac);
  }

  testWidgets('a tab picked lists its agent’s skills', (tester) async {
    final fake = scopeFake();
    final d = await pumpSettingsApp(tester, fake, SettingsSection.skills);
    await tester.tap(find.text('Ante'));
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<ListSkillsRequest>().last.agent, 'ante');
    expect(d.skillsAgent, 'ante');
    d.dispose();
  }, variant: onMac);

  for (final width in [1700.0, 720.0]) {
    testWidgets('MCP servers, ${width.toInt()} wide: the path bar alone, two '
        'thirds of the row where there’s room, its actions on the title’s '
        'row', (tester) async {
      final d = await pumpSettingsApp(
        tester,
        scopeFake(),
        SettingsSection.mcp,
        size: Size(width, 900),
      );
      expect(tester.takeException(), isNull);
      expectTextInside(tester, width);
      expect(find.byType(AgentTabs), findsNothing);
      final page = tester.getRect(find.byType(ScopeBar));
      final bar = tester.getRect(find.byType(PathBar));
      expect(
        bar.width,
        width > 1000
            ? moreOrLessEquals((page.width - 12) * 2 / 3, epsilon: 1)
            : page.width,
      );
      if (width > 1000) {
        expect(
          tester.getCenter(buttonLabeled('Check again')).dy,
          moreOrLessEquals(
            tester.getCenter(find.text('MCP servers').last).dy,
            epsilon: 1,
          ),
        );
      }
      d.dispose();
    }, variant: onMac);
  }
}
