import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/settings.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';
import 'mcp_agents_fixtures.dart';

// The MCP page with three agents at full size, to look at (`make renders
// TEST=test/mcp_agents_renders_test.dart`); its tests are
// mcp_agents_test.dart.
void main() {
  setUpAll(loadFonts);
  rendersOnly();

  for (final tokens in [Tokens.dark, Tokens.light]) {
    for (final width in [1700.0, 720.0]) {
      final at = '${width.toInt()}_${tokens.brightness.name}';
      for (final (name, folded, ante, claude, only) in _pages) {
        renderTest('three agents, $name, $at', (tester) async {
          mcpFolded.value = folded;
          final (_, d) = await threeAgents(
            tester,
            ante: ante,
            claude: claude ?? claudeServers,
            claudeError: claude == null ? '' : 'claude mcp list: exit status 1',
            only: only,
          );
          await mcpPage(tester, d, size: Size(width, 1500), tokens: tokens);
          viewport(tester, Size(width, 1500));
          await tester.pumpAndSettle();
          await render(
            tester,
            find.byType(MaterialApp),
            'mcp_three_${name}_$at',
          );
          await closeView(tester, d);
        });
      }
      // Scrolled to the page's end, PiG's part folds, then Ante's under it:
      // each header stays where it was.
      renderTest('three agents, folded at the page’s end, $at', (tester) async {
        final (_, d) = await threeAgents(tester);
        await mcpPage(tester, d, size: Size(width, 800), tokens: tokens);
        viewport(tester, Size(width, 800));
        await tester.pumpAndSettle();
        final scroll = mcpScroll(tester);
        scroll.jumpTo(scroll.maxScrollExtent);
        await tester.pumpAndSettle();
        await render(tester, find.byType(MaterialApp), 'mcp_end_open_$at');
        await tester.tap(find.text('PiG'));
        await tester.pump(const Duration(milliseconds: 100));
        await render(tester, find.byType(MaterialApp), 'mcp_end_folding_$at');
        await tester.pumpAndSettle();
        await render(tester, find.byType(MaterialApp), 'mcp_end_folded_$at');
        await tester.tap(find.text('Ante'));
        await tester.pumpAndSettle();
        await render(tester, find.byType(MaterialApp), 'mcp_end_both_$at');
        await closeView(tester, d);
      });
    }
  }
}

const _all = {'claude', 'ante', 'pig'};

/// The pages drawn: a name, the agents folded, Ante's servers, Claude's
/// with logins wanted and a failed check (null: plain ones), and the
/// agents on the page.
final _pages =
    <
      (
        String,
        Set<String>,
        List<McpServer> Function(),
        List<McpServer> Function()?,
        Set<String>,
      )
    >[
      ('open', {}, anteServers, null, _all),
      ('folded', {'ante'}, anteServers, null, _all),
      ('folded_failed', {'ante'}, anteFailed, null, _all),
      ('all_folded', _all, anteFailed, null, _all),
      ('problems_open', {}, anteFailed, claudeLogins, _all),
      ('problems_folded', _all, anteFailed, claudeLogins, _all),
      ('alone', {}, anteFailed, null, {'ante'}),
    ];
