import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';
import 'scope_bar_fixture.dart';
import 'settings_harness.dart';

// The Skills page's agent tabs and path bar, and the MCP page's path bar,
// in the whole window, to look at (`make renders
// TEST=test/scope_bar_renders_test.dart`); their tests are
// agent_tabs_test.dart, path_bar_test.dart and scope_bar_test.dart.
void main() {
  setUpAll(loadFonts);
  rendersOnly();

  Future<void> shot(
    WidgetTester tester,
    String name, {
    required double width,
    Brightness brightness = Brightness.dark,
    int count = 7,
    String? folder,
    SettingsSection section = SettingsSection.skills,
    bool openMore = false,
  }) async {
    final d = await pumpSettingsApp(
      tester,
      scopeFake(count: count),
      section,
      size: Size(width, 1000),
      brightness: brightness,
    );
    // Picked in its path bar, the chat staying in its own: a long one in
    // the window behind overflows the transcript's empty state today.
    if (folder != null) {
      d.showSkills(folder);
      await tester.pumpAndSettle();
    }
    if (openMore) {
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
    }
    await render(tester, find.byType(MaterialApp), 'agent-tabs-$name');
    d.dispose();
  }

  for (final b in Brightness.values) {
    for (final w in [1700.0, 720.0]) {
      renderTest('skills, 7 agents, ${w.toInt()}, ${b.name}', (tester) async {
        await shot(
          tester,
          'skills-7-${w.toInt()}-${b.name}',
          width: w,
          brightness: b,
        );
      }, variant: onMac);
    }
  }
  renderTest('skills, 3 agents', (tester) async {
    await shot(tester, 'skills-3-1700-dark', width: 1700, count: 3);
  }, variant: onMac);
  for (final w in [1700.0, 1100.0, 720.0]) {
    renderTest('skills, 12 agents, ${w.toInt()}', (tester) async {
      await shot(tester, 'skills-12-${w.toInt()}-dark', width: w, count: 12);
    }, variant: onMac);
  }
  renderTest('skills, 12 agents, More open', (tester) async {
    await shot(
      tester,
      'skills-12-1100-more-open-dark',
      width: 1100,
      count: 12,
      openMore: true,
    );
  }, variant: onMac);
  renderTest('skills, a long folder', (tester) async {
    await shot(
      tester,
      'skills-long-folder-720-dark',
      width: 720,
      folder: longFolder,
    );
  }, variant: onMac);
  for (final w in [1700.0, 720.0]) {
    renderTest('mcp, ${w.toInt()}', (tester) async {
      await shot(
        tester,
        'mcp-${w.toInt()}-dark',
        width: w,
        section: SettingsSection.mcp,
      );
    }, variant: onMac);
  }
}
