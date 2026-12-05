import 'dart:async';

import 'package:nushi/agents/agents.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/native/conventions.dart' show phoneHost;

/// What a trust card holds back until its folder's code is approved; each
/// case says what didn't happen when the card is left unanswered.
enum TrustFor {
  /// A new chat starting in the folder.
  start,

  /// An agent's session opening as a chat in the folder.
  open,

  /// A chat moving into the folder.
  move;

  /// "Didn't start Claude in site", for [agent] (Agent.name) and the
  /// folder's shown name [where].
  String didnt(String agent, String where) => switch (this) {
    start => "Didn't start ${agentTitle(agent)} in $where",
    open => "Didn't open the session in $where",
    move => "Didn't move the chat to $where",
  };
}

/// What [folder] would have the agent run, shown before a chat starts or
/// moves there; [answer] is true for "Start anyway".
class TrustAsk {
  new(this.folder, this.action, this.runs, this.agent, {this.shownAs});

  final String folder;

  /// What the card calls the folder, when not its name: "Pull request
  /// #12" for a pull request's head, checked out in a worktree since gone.
  final String? shownAs;
  final TrustFor action;
  final List<FolderRun> runs;
  final String agent; // the agent that runs them (Agent.name)
  final answer = Completer<bool>();

  void decide({required bool start}) {
    if (!answer.isCompleted) answer.complete(start);
  }

  /// What didn't happen, said when the user leaves the card unanswered:
  /// "Didn't start Claude in site: its code wasn't approved."
  String get left =>
      "${action.didnt(agent, _where)}: its code wasn't approved.";

  String get _where => shownAs ?? folder.substring(folder.lastIndexOf('/') + 1);
}

/// A move the phone has no card to ask about: the folder runs code of its
/// own, and the phone asks that only on its new-chat screen. It ends the
/// move saying where to approve it, rather than leave it waiting on a
/// card no screen shows.
class TrustOnComputer implements Exception {
  new(this.ask);

  final TrustAsk ask;

  @override
  String toString() =>
      '${ask.action.didnt(ask.agent, ask._where)}: its folder runs code of '
      'its own. Move it from your ${phoneHost.machine}, where you can '
      'approve that.';
}
