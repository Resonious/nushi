import 'dart:async';

import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/tasks/background_commands.dart';
import 'package:nushi/tasks/subagents.dart';

/// Stops the subagent or background command [callId] started, alone; it
/// shows as stopped once the agent says so. Its Future ends with that,
/// or after [_windsDown] at most (an agent that never says so leaves no
/// Stop busy for good), so the Stop that asked stays busy while the task
/// winds down rather than flipping back (ADR 0153); its error is the
/// Stop's to show.
Future<void> stopTask(Daemon daemon, ChatState chat, String callId) async {
  await daemon.client.stopTask(
    StopTaskRequest(chatId: chat.id, callId: callId),
  );
  await _ended(chat, callId);
}

/// How long a stopped task's Stop stays busy at most, waiting for the
/// agent to say it ended.
const _windsDown = Duration(seconds: 10);

/// Waits until [chat] no longer shows [callId]'s task running, or
/// [_windsDown].
Future<void> _ended(ChatState chat, String callId) {
  if (!_runs(chat, callId)) return Future.value();
  final done = Completer<void>();
  void check() {
    if (!_runs(chat, callId) && !done.isCompleted) done.complete();
  }

  chat.addListener(check);
  final timer = Timer(_windsDown, () {
    if (!done.isCompleted) done.complete();
  });
  return done.future.whenComplete(() {
    timer.cancel();
    chat.removeListener(check);
  });
}

/// Whether [chat] shows [callId]'s subagent or background command running.
bool _runs(ChatState chat, String callId) {
  final items = chat.withRunning;
  return subagentsOf(items)
          .any((s) => s.call.id == callId && subagentRunning(s)) ||
      backgroundCommandsOf(items)
          .any((it) => it.id == callId && commandRunning(it));
}

/// The stop button of a running subagent or background command: busy from
/// its press until the task has ended, and one press with the task's other
/// Stops (its row's, its pane's, the widget's), whichever was pressed.
Widget stopButton(
  BuildContext context,
  Daemon daemon,
  ChatState chat,
  String callId, {
  double size = 14,
  double padding = 5,
}) => IconTap(
  Icons.stop_rounded,
  tooltip: 'Stop',
  size: size,
  padding: padding,
  onTap: () => stopTask(daemon, chat, callId),
  guard: ('stop task', chat.id, callId),
);
