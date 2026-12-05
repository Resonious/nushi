import 'package:flutter/foundation.dart' show immutable;

/// Settings' sections, in the order the nav lists them (their icons are
/// the nav's, `settings_nav.dart`).
enum SettingsSection {
  general('General'),
  appearance('Appearance'),
  terminal('Terminal'),
  shortcuts('Keyboard shortcuts'),
  history('Chat history'),
  usage('Usage'),
  remote('Remote access'),
  agents('Agents'),
  mcp('MCP servers'),
  skills('Skills'),
  jira('Jira'),
  github('GitHub'),
  logs('Logs & advanced');

  new(this.title);

  final String title;
}

/// What shows in the chat's place beside the sidebar: the chat itself, or
/// a view that takes its place. One at a time, so the views can't
/// disagree; the trust card shows over whichever it is. Settings isn't
/// one: it opens over the window ([SettingsAt], ADR 0087). A new place
/// gets its row in `same_screen_test.dart` (what a relaunch brings back),
/// whose switch over these won't compile without it.
@immutable
sealed class Place {
  const new();

  @override
  bool operator ==(Object other) => other.runtimeType == runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// The selected chat, or what shows when none is.
final class ChatPlace extends Place {
  const new();
}

/// Settings open over the window at [section] (ADR 0087); [agent] is the
/// row Settings › Agents marks (a chat that couldn't start it sent you
/// there).
@immutable
final class SettingsAt {
  const new(this.section, {this.agent});

  final SettingsSection section;
  final String? agent;

  @override
  bool operator ==(Object other) =>
      other is SettingsAt && other.section == section && other.agent == agent;

  @override
  int get hashCode => Object.hash(section, agent);
}

/// The Jira view (⌘J).
final class JiraPlace extends Place {
  const new();
}

/// The GitHub view (⌘G).
final class GitHubPlace extends Place {
  const new();
}
