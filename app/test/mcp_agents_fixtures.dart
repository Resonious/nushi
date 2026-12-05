// Three agents' MCP servers on one page (Claude's, Ante's and PiG's), for
// the tests and renders of its agents' parts: a fake daemon with them, and the
// page on it.
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/agents/mcp/mcp.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';

/// Claude's servers: one of yours, one of the project's.
List<McpServer> claudeServers() => [
  McpServer(
    name: 'example-gateway',
    scope: 'user',
    configJson: '{"type":"http","url":"https://mcp.example.com/mcp"}',
    state: 'connected',
  ),
  McpServer(
    name: 'local-tools',
    scope: 'project',
    configJson: '{"command":"local-tools-mcp","args":["--stdio"]}',
    state: 'connected',
    approved: true,
  ),
];

/// Claude's servers with two claude.ai connectors that need a login.
List<McpServer> claudeLogins() => [
  ...claudeServers(),
  for (final name in ['example-calendar', 'example-drive'])
    McpServer(
      name: name,
      scope: 'claudeai',
      configJson: '{"type":"http","url":"https://mcp.example.com/$name"}',
      state: 'needs_auth',
    ),
];

/// Ante's servers: both connected.
List<McpServer> anteServers() => [
  McpServer(
    name: 'notes-index',
    scope: 'user',
    source: '/Users/me/.ante/settings.json',
    configJson: '{"command":"notes-index-mcp"}',
    state: 'connected',
  ),
  McpServer(
    name: 'web-fetch',
    scope: 'user',
    source: '/Users/me/.ante/settings.json',
    configJson: '{"url":"https://fetch.example.com/mcp"}',
    state: 'connected',
  ),
];

/// Ante's servers with one that failed to connect.
List<McpServer> anteFailed() => [
  anteServers().first,
  anteServers().last.deepCopy()
    ..state = 'failed'
    ..detail = 'connect: connection refused',
];

/// PiG's servers: one of yours, one of the folder's.
List<McpServer> pigServers() => [
  McpServer(
    name: 'search',
    scope: 'user',
    source: '/Users/me/.pig/agent/mcp.json',
    configJson: '{"command":"search-mcp"}',
    state: 'connected',
  ),
  McpServer(
    name: 'lint',
    scope: 'project',
    source: '/Users/me/site/.pig/mcp.json',
    configJson: '{"command":"lint-mcp"}',
    state: 'connected',
  ),
];

/// Claude's servers with one in each state that needs you: two need a
/// login, one failed, a project's waits for approval and an approved
/// one's folder isn't trusted.
List<McpServer> claudeEveryState() => [
  ...claudeLogins(),
  McpServer(
    name: 'harbor-index',
    scope: 'user',
    configJson: '{"type":"http","url":"https://harbor.example.test/mcp"}',
    state: 'failed',
    detail: 'connect: connection refused',
  ),
  McpServer(
    name: 'lantern-docs',
    scope: 'project',
    configJson: '{"command":"lantern-docs-mcp"}',
    state: 'pending',
  ),
  McpServer(
    name: 'quill-format',
    scope: 'project',
    configJson: '{"command":"quill-format-mcp"}',
    state: 'pending',
    approved: true,
  ),
];

/// PiG's servers in a folder PiG doesn't trust: the folder's own isn't
/// loaded.
List<McpServer> pigUntrusted() => [
  pigServers().first,
  pigServers().last.deepCopy()
    ..state = ''
    ..untrusted = true,
];

/// A fake daemon with Claude's, Ante's and PiG's MCP servers, each
/// agent's list from its function, so a test can change what the next
/// check finds; [claudeError] is what Claude's check says went wrong.
/// [only] keeps the page to those agents; [pigTrusted] is whether PiG
/// trusts the folder.
Future<(FakeDaemon, Daemon)> threeAgents(
  WidgetTester tester, {
  List<McpServer> Function() claude = claudeServers,
  List<McpServer> Function() ante = anteServers,
  List<McpServer> Function() pig = pigServers,
  String claudeError = '',
  Set<String> only = const {'claude', 'ante', 'pig'},
  bool pigTrusted = true,
}) async {
  final fake = FakeDaemon([])
    ..answer = (input) => switch (input) {
      ListMcpServersRequest(agent: 'ante') => ListMcpServersResponse(
        servers: ante(),
      ),
      ListMcpServersRequest(agent: 'pig') => ListMcpServersResponse(
        servers: pig(),
        folderTrusted: pigTrusted,
      ),
      ListMcpServersRequest() => ListMcpServersResponse(
        servers: claude(),
        checkError: claudeError,
      ),
      _ => null,
    };
  for (final a in fake.agents) {
    a
      ..mcp = only.contains(a.name)
      ..mcpUserOnly = a.name == 'ante';
  }
  return (fake, await fake.connect(tester));
}

/// The MCP page on [d] at [size], settled; [still] as Reduce Motion is.
Future<void> mcpPage(
  WidgetTester tester,
  Daemon d, {
  Size size = const Size(1000, 1400),
  Tokens tokens = Tokens.dark,
  bool? still,
}) async {
  viewport(tester, size, ratio: 3);
  await tester.pumpWidget(
    themed(
      McpView(daemon: d, folder: '/Users/me/site'),
      tokens: tokens,
      banner: false,
      still: still,
    ),
  );
  await tester.pumpAndSettle();
}

/// The MCP page's scroll.
ScrollPosition mcpScroll(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;
