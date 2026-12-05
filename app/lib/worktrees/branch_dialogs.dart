import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/ask_text.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';

/// Rename branch…, from the Environment widget of a worktree chat; true
/// once renamed. The daemon checks the name as git does, and refuses a
/// branch that's on a remote (renamed here, it would no longer match it);
/// the dialog shows why. The worktree's folder keeps its name.
Future<bool> renameBranch(
  BuildContext context,
  ChatState chat,
  Daemon daemon,
) async {
  final wt = chat.worktree!;
  final folder = wt.path.split('/').last;
  final name = await askText(
    context,
    title: 'Rename branch',
    action: 'Rename',
    initial: wt.branch,
    note:
        'Its worktree stays in .worktrees/$folder, and the chat’s title '
        'no longer names it.',
    code: true,
    check: (name) async {
      try {
        await daemon.client.renameBranch(
          RenameBranchRequest(chatId: chat.id, branch: name),
        );
        return null;
      } on Object catch (e) {
        return errorText(e);
      }
    },
  );
  return name != null;
}

/// The name of a new branch, from the folder's [from]; the daemon checks
/// it as git does. Null when cancelled.
Future<String?> askNewBranch(BuildContext context, String from) => askText(
  context,
  title: 'New branch',
  action: 'Create',
  note: 'From $from; uncommitted changes go along.',
  code: true,
);
