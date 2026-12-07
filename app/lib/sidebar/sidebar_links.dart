import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/jira/jira_set_up.dart';
import 'package:nushi/sidebar/sidebar.dart';
import 'package:nushi/theme/theme.dart';

/// The links over the sidebar's foot: the views in the chat's place, Jira
/// and GitHub (each again closes it), and Settings, which opens over the
/// window (ADR 0087), as quiet rows; the open view's is filled as the open
/// chat's. Jira's shows only once a site is set up ([JiraSetUp]); without
/// one, its view is still in the View menu, on ⌘J and in the palette, and
/// Settings › Jira adds one. The rows sit at the sidebar's foot, so Jira's
/// coming or going moves only the chats' list's end, never GitHub or
/// Settings. MCP servers and Skills are Settings' sections, reached there,
/// from a chat's ⋯ and from the palette.
class SidebarLinks extends StatelessWidget {
  const new(this.daemon, {super.key});

  final Daemon daemon;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    Widget row(
      String label,
      IconData icon,
      VoidCallback onTap, {
      required bool open,
    }) => Tap(
      selected: open,
      fill: open ? t.accentSoft : null, // as the open chat's row
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: SizedBox(
        height: 32,
        child: Row(
          children: [
            Icon(icon, size: 16, color: open ? t.text : t.textSecondary),
            const SizedBox(width: 10),
            Text(
              label,
              style: theme.ui(
                open ? t.text : t.textSecondary,
                weight: open ? FontWeight.w600 : null,
              ),
            ),
          ],
        ),
      ),
    );
    // Quiet rows on the window's background, no line over them (ADR 0111).
    return Padding(
      padding: const EdgeInsets.fromLTRB(Sidebar.start, 6, Sidebar.end, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder(
            valueListenable: JiraSetUp.of(daemon),
            builder: (context, setUp, _) => setUp ?? false
                ? row(
                    'Jira',
                    Icons.task_alt,
                    open: daemon.place is JiraPlace,
                    () => daemon.toggle(const JiraPlace()),
                  )
                : const SizedBox.shrink(),
          ),
          row(
            'GitHub',
            Icons.merge_type,
            open: daemon.place is GitHubPlace,
            () => daemon.toggle(const GitHubPlace()),
          ),
          // Settings opens over the window, never a place (ADR 0087).
          row(
            'Settings',
            Icons.settings_outlined,
            open: false,
            daemon.openSettings,
          ),
        ],
      ),
    );
  }
}
