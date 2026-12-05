import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/text/plain_text.dart';

/// The daemon's Restart ([label]), which reads Restarting… while it
/// restarts, at the width of the wider of the two; what a restart stops
/// is asked first ([restartDaemonAsking]).
class RestartDaemonButton extends StatelessWidget {
  const new(
    this.daemon, {
    super.key,
    this.label = 'Restart',
    this.kind = ButtonKind.secondary,
  });

  final Daemon daemon;
  final String label;
  final ButtonKind kind;

  @override
  Widget build(BuildContext context) => Button(
    label: daemon.restarting ? 'Restarting…' : label,
    roomFor: ['Restarting…', label],
    kind: kind,
    onPressed: daemon.restarting
        ? null
        : () => restartDaemonAsking(context, daemon),
  );
}

/// Restarts the daemon (the bundled one), first asking when that stops
/// something: a turn running, a chat with an agent, or a terminal running
/// a command (in any chat, an asleep one's too: its terminals end with the
/// daemon).
Future<void> restartDaemonAsking(BuildContext context, Daemon daemon) async {
  final awake = daemon.chats.values
      .where((c) => !c.asleep && !c.archived && c.canSleep)
      .length;
  final busy = daemon.chats.values.where((c) => c.busy).length;
  final running = await _runningTerminals(daemon);
  if (!context.mounted) return;
  final programs = running?.map((p) => '“$p”').join(', ');
  if (busy + awake > 0 || running == null || running.isNotEmpty) {
    final what = busy > 0
        ? 'It stops ${counted(busy, 'running turn')} and restarts '
              'terminals. Chats reopen when you next use them.'
        : awake > 0
        ? "Chats' agents stop and terminals restart; chats reopen when "
              'you next use them.'
        : 'Terminals restart, without their output.';
    final ok = await confirm(
      context,
      'Restart the daemon?',
      programs == null || programs.isEmpty
          ? what
          : '$what It ends what runs in them: $programs.',
      'Restart',
      destructive: busy > 0,
    );
    if (!ok) return;
  }
  if (!context.mounted) return;
  await tryOrShow(context, daemon.restartDaemon);
}

/// What runs in the chats' terminals (each foreground program), or null
/// when the daemon couldn't say. A daemon that doesn't answer within
/// [_terminalsWait] couldn't say: a stuck one is a reason to restart, and
/// Restart would otherwise do nothing at all.
Future<List<String>?> _runningTerminals(Daemon daemon) async {
  try {
    final lists = await Future.wait([
      for (final c in daemon.chats.values)
        if (!c.archived)
          daemon.client.listTerminals(ListTerminalsRequest(chatId: c.id)),
    ]).timeout(_terminalsWait);
    return [
      for (final l in lists)
        for (final t in l.terminals)
          if (t.program.isNotEmpty && !t.exited) t.program,
    ];
  } on Object {
    return null;
  }
}

/// How long Restart waits for the chats' terminals before asking anyway.
const _terminalsWait = Duration(seconds: 2);
