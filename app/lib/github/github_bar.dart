import 'package:flutter/services.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/github_filters.dart';
import 'package:nushi/keys/keys.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/text/text_width.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/window/panes.dart';

/// Review requested's choice: "Only me" (pull requests asking me by
/// name) or "Me and my teams" (a team of mine asked too).
class Whose extends StatelessWidget {
  const new({required this.onPick, super.key});

  final ValueChanged<bool> onPick;

  @override
  Widget build(BuildContext context) {
    final teams = githubTeamReviews.value;
    return MenuField(
      compact: true,
      entries: [
        MenuEntry('Only me', checked: !teams, onPick: () => onPick(false)),
        MenuEntry(
          'Me and my teams',
          checked: teams,
          onPick: () => onPick(true),
        ),
      ],
      label: Text(teams ? 'Me and my teams' : 'Only me'),
    );
  }
}

/// The view's bar: the host shown (a menu of the others), which
/// repositories (all, the known folders', some owners'; those hidden),
/// the span of time, Refresh, Close.
class GitHubBar extends StatelessWidget {
  const new({
    required this.hosts,
    required this.host,
    required this.known,
    required this.knownRepos,
    required this.owners,
    required this.hidden,
    required this.seen,
    required this.onOwners,
    required this.onHidden,
    required this.onDays,
    required this.loading,
    required this.onHost,
    required this.onKnown,
    required this.onRefresh,
    required this.onClose,
    super.key,
    this.updated,
    this.failed = false,
  });

  final List<GitHubHost> hosts;
  final GitHubHost? host;
  final bool known;
  final int knownRepos;
  final List<String> owners;
  final List<String> hidden;
  final List<String> seen;
  final ValueChanged<List<String>> onOwners;
  final ValueChanged<List<String>> onHidden;
  final ValueChanged<int> onDays;
  final bool loading;
  final DateTime? updated;

  /// The last quiet poll failed: [updated] is the last answer's time.
  final bool failed;
  final ValueChanged<String> onHost;
  final ValueChanged<bool> onKnown;
  final VoidCallback onRefresh;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final h = host;
    return PaneHeader(
      plain: true,
      inset: 20,
      end: 8,
      lead: Row(
        children: [
          Text('GitHub', style: theme.ui(t.text, weight: FontWeight.w600)),
          // The filters in a row of their own: a Flexible beside a Spacer would
          // take half the free width, leaving the buttons mid-bar.
          Expanded(
            child: Row(
              children: [
                const SizedBox(width: 12),
                if (hosts.length > 1)
                  MenuField(
                    compact: true,
                    entries: [
                      for (final x in hosts)
                        MenuEntry(
                          x.host,
                          detail: x.login,
                          checked: x.host == h?.host,
                          onPick: () => onHost(x.host),
                        ),
                    ],
                    label: Text(h?.host ?? ''),
                  )
                else if (h != null)
                  Flexible(child: _Account(h)),
                const SizedBox(width: 12),
                if (h != null) ...[
                  Flexible(
                    child: ReposMenu(
                      known: known,
                      knownRepos: knownRepos,
                      owners: owners,
                      hidden: hidden,
                      seen: seen,
                      onKnown: onKnown,
                      onOwners: onOwners,
                      onHidden: onHidden,
                    ),
                  ),
                  const SizedBox(width: 12),
                  ValueListenableBuilder(
                    valueListenable: githubDays,
                    builder: (context, days, _) =>
                        UpdatedMenu(days: days, onPick: onDays),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (updatedLine(updated, loading: loading, failed: failed)
              case final line?)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: updatedText(
                context,
                line,
                failed: failed && !loading,
                // Narrow, the filters keep their room.
                short: MediaQuery.sizeOf(context).width < 1000,
              ),
            ),
          IconTap(
            Icons.refresh,
            tooltip: withKey('Refresh', cmdLabel(LogicalKeyboardKey.keyR)),
            onTap: onRefresh,
          ),
          IconTap(
            Icons.close,
            tooltip: withKey('Close', 'Esc'),
            onTap: onClose,
          ),
        ],
      ),
    );
  }
}

/// Who on which host, in the bar: "mona on github.com" ("github.com, mona"
/// read as two things). Where both don't fit, " on github.com" is what
/// gives way, dropped whole and said on hover, so the login shows whole
/// (issue 119); only a login too long for the room alone is cut.
class _Account extends StatelessWidget {
  const new(this.host);

  final GitHubHost host;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final style = theme.ui(theme.t.textSecondary, size: 12);
    final h = host;
    final both = h.login.isEmpty ? h.host : '${h.login} on ${h.host}';
    return LayoutBuilder(
      builder: (context, box) {
        final fits = textWidth(context, both, style) <= box.maxWidth;
        final text = Text(
          fits || h.login.isEmpty ? both : h.login,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
        return fits || h.login.isEmpty ? text : tooltip(context, both, text);
      },
    );
  }
}
