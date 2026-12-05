import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/status.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/drawn.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/tasks/subagents.dart';
import 'package:nushi/tasks/task_pane.dart';
import 'package:nushi/text/clock.dart';
import 'package:nushi/theme/theme.dart';

/// The tool calls that left a command running in the background, in order.
List<Item> backgroundCommandsOf(List<Item> items) => [
  for (final it in items)
    if (it.hasBackgroundCommand()) it,
];

/// A background command's state in a few words: "running, 12s", "done,
/// exited with code 0, 15s", "stopped", or "started" (and how
/// long ago, when the daemon saw it) when its end can't be known.
String commandState(Item it) {
  final sh = it.backgroundCommand;
  final since = msTime(sh.started.toInt());
  final end = commandRunning(it) ? clock() : msTime(sh.ended.toInt());
  return switch (sh.state) {
    'started' => [
      'started',
      if (since != null) '${elapsed(clock().difference(since))} ago',
    ].join(' '),
    _ => [
      sh.state,
      if (sh.end.isNotEmpty && sh.state != 'stopped') sh.end,
      if (since != null && end != null) elapsed(end.difference(since)),
    ].join(', '),
  };
}

/// The command's last line of output, if it wrote any.
String lastLine(Item it) =>
    it.backgroundCommand.output.trimRight().split('\n').last.trim();

/// [commandState] in [style], red once it failed, ticking and shining while
/// it runs.
Widget commandStateText(BuildContext context, Item it, TextStyle style) =>
    Align(
      alignment: Alignment.centerLeft,
      child: Shine(
        on: commandRunning(it),
        child: LiveText(
          () => commandState(it),
          live: commandRunning(it),
          style: it.backgroundCommand.state == 'failed'
              ? style.copyWith(color: NushiTheme.of(context).t.crashed)
              : style,
        ),
      ),
    );

/// A background command beside the chat, left of the details panel: the
/// command, its state, and its output as far as the daemon has read it.
/// Stop stops it while it runs; × closes it.
class BackgroundCommandPane extends StatelessWidget {
  const new({
    required this.chat,
    required this.daemon,
    required this.id,
    required this.onClose,
    super.key,
  });

  final ChatState chat;
  final Daemon daemon;
  final String id; // the tool call that started it
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    return ListenableBuilder(
      // Its output streams in on ChatState.streamed.
      listenable: Listenable.merge([chat, chat.streamed]),
      builder: (context, _) {
        final it = backgroundCommandsOf(chat.withRunning)
            .where((it) => it.id == id)
            .firstOrNull;
        final small = theme.ui(t.textMuted, size: 12);
        final code = theme.code(t.text, size: 12);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TaskPaneHeader(
              chat: chat,
              daemon: daemon,
              id: id,
              title: Row(
                children: [
                  Icon(Icons.terminal, size: 14, color: t.textSecondary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      it?.title ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: code,
                    ),
                  ),
                ],
              ),
              stoppable: it != null && commandRunning(it),
              onClose: onClose,
            ),
            Expanded(
              child: it == null
                  ? const PaneGone('This command is no longer in the chat.')
                  : SelectionArea(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: t.codeBlock,
                              borderRadius: BorderRadius.circular(
                                NushiTheme.control,
                              ),
                            ),
                            child: Text('\$ ${it.title}', style: code),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            spacing: 6,
                            children: [
                              Flexible(
                                child: commandStateText(context, it, small),
                              ),
                              TaskMark(it.backgroundCommand.state),
                            ],
                          ),
                          if (it.backgroundCommand.state == 'started')
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                'It may still run: its agent stopped first.',
                                style: small,
                              ),
                            ),
                          const SizedBox(height: 14),
                          Text(
                            commandRunning(it) ? 'Output so far' : 'Output',
                            style: theme.ui(
                              t.textSecondary,
                              size: 12,
                              weight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: t.codeBlock,
                              borderRadius: BorderRadius.circular(
                                NushiTheme.control,
                              ),
                            ),
                            child: Text(
                              it.backgroundCommand.output.isNotEmpty
                                  ? it.backgroundCommand.output
                                  : commandRunning(it)
                                  ? 'None yet'
                                  : 'None',
                              style: it.backgroundCommand.output.isEmpty
                                  ? small
                                  : code,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}
