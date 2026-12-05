import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/daemon/restart_daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/motion/slides.dart';
import 'package:nushi/theme/theme.dart';

/// Over the app while the daemon is older than the bundled one and
/// restarts into it by itself once nothing runs (Daemon.updatesWhenIdle),
/// with a way to restart now where the app can stop it. A daemon below
/// the app's floor ([apiFloor]) gets [OutdatedScreen] instead.
class DaemonUpdateBar extends StatelessWidget {
  const new(this.daemon, {super.key});

  final Daemon daemon;

  @override
  Widget build(BuildContext context) {
    return TopBar(
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: ListenableBuilder(
              listenable: daemon,
              builder: (context, _) => _Waiting(daemon),
            ),
          ),
          ListenableBuilder(
            listenable: daemon,
            builder: (context, _) => Button(
              label: daemon.restarting ? 'Restarting…' : 'Restart now',
              roomFor: const ['Restarting…', 'Restart now'],
              // What it stops is asked first.
              onPressed: daemon.restarting
                  ? null
                  : () => restartDaemonAsking(context, daemon),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Nushi will update its daemon when the chats are idle.", then what it
/// waits for, each a link to its chat: "Waiting for: Fix the login
/// redirect (working), a terminal running npm run dev in Release notes".
class _Waiting extends StatelessWidget {
  const new(this.daemon);

  final Daemon daemon;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final style = theme.ui(t.textSecondary, size: 12);
    final holds = [
      for (final h in daemon.restartHolds)
        if (daemon.chats[h.chatId] case final c?) (h, c),
    ];
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        Text(
          'Nushi will update its daemon when the chats are idle.',
          style: style,
        ),
        if (holds.isNotEmpty) Text('Waiting for:', style: style),
        // Each its own wrap: in a narrow bar, a chat's link and what it
        // runs go to the next line rather than past the bar's edge.
        for (final (i, (h, c)) in holds.indexed)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (h.terminal) Text('a terminal ${h.why} in ', style: style),
              LinkText(
                c.shownTitle,
                size: 12,
                tooltip: 'Show the chat',
                onTap: () => daemon.select(c.id),
              ),
              Text(
                '${h.terminal ? '' : ' (${h.why})'}'
                '${i < holds.length - 1 ? ',' : ''}',
                style: style,
              ),
            ],
          ),
      ],
    );
  }
}

/// Says the daemon is older than the app, with a way to restart it (where
/// the app can't stop it, how to): the app shows nothing else until it
/// has. For a daemon below [apiFloor] (asked meanwhile to restart once
/// idle, so it clears by itself), or one with no bundled daemon to restart
/// into. The chats are hidden behind it, so while the daemon waits for
/// idle it says what for, and Restart daemon asks before it stops
/// anything (a permission card no one can see would hold it for ever).
class OutdatedScreen extends StatelessWidget {
  const new(this.daemon, {super.key});

  final Daemon daemon;

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: daemon, builder: _build);

  Widget _build(BuildContext context, Widget? _) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final waits = daemon.updating && daemon.restartsWhenIdle;
    final holds = [
      for (final h in daemon.restartHolds)
        if (daemon.chats[h.chatId] case final c?)
          if (h.terminal)
            'a terminal ${h.why} in ${c.shownTitle}'
          else
            '${c.shownTitle} (${h.why})',
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              waits
                  ? 'The daemon is older than this app. It restarts into the '
                        'new one by itself once the chats are idle; '
                        'restarting now stops running turns and restarts '
                        'terminals.'
                  : 'The daemon is older than this app. Restarting it stops '
                        'running turns and restarts terminals; chats reopen as '
                        'you open them.',
              textAlign: TextAlign.center,
              style: theme.ui(t.textSecondary),
            ),
            if (waits && holds.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Waiting for: ${holds.join(', ')}',
                textAlign: TextAlign.center,
                style: theme.ui(t.textMuted, size: 12),
              ),
            ],
            const SizedBox(height: 14),
            if (daemon.bundled != null)
              Button(
                label: daemon.restarting ? 'Restarting…' : 'Restart daemon',
                roomFor: const ['Restarting…', 'Restart daemon'],
                kind: ButtonKind.primary,
                // What it stops is asked first.
                onPressed: daemon.restarting
                    ? null
                    : () => restartDaemonAsking(context, daemon),
              )
            else
              Text('make stop daemon', style: theme.code(t.textMuted)),
          ],
        ),
      ),
    );
  }
}
