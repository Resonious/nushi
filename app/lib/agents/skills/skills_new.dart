import 'package:nushi/agents/agents.dart';
import 'package:nushi/agents/skills/skills_list.dart';
import 'package:nushi/chats/sign_in.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';

/// New skill…: a new chat with the list's agent in its folder, with a
/// message asking it to write the skill in its box, to read, change and
/// send. Nothing is sent here, and Nushi writes nothing (ADR 0052). The
/// skill goes in the shared .agents/skills, in the standard front matter,
/// when the agent reads it; for Claude, which doesn't yet, it asks first:
/// .claude/skills, or .agents/skills and a link from the Skills view.
Future<void> newSkill(BuildContext context, SkillsList list) async {
  final daemon = list.daemon;
  final title = agentTitle(list.agent);
  var shared = true;
  if (!list.list.readsShared) {
    final choice = await showDialog<bool>(
      context: context,
      builder: (context) => nushiDialog(
        'New skill for $title',
        Text(
          '$title doesn’t read .agents/skills yet: put it in .claude/skills '
          'instead, or link it there. In .agents/skills, the other agents '
          'that read that folder get it too; once it’s written, “Link for '
          '$title…” in its menu gives it to $title.',
        ),
        [
          Button(label: 'Cancel', onPressed: () => Navigator.pop(context)),
          Button(
            label: 'In .agents/skills',
            onPressed: () => Navigator.pop(context, true),
          ),
          Button(
            label: 'In .claude/skills',
            kind: ButtonKind.primary,
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
          ),
        ],
      ),
    );
    if (choice == null) return;
    shared = choice;
  }
  if (!context.mounted) return;
  // The chat is the work now: Settings shuts first (ADR 0087).
  daemon.closeSettings();
  String? started;
  await startSigningIn(context, daemon, () async {
    started = await daemon.startChat(list.folder, list.agent);
  });
  // By id: under a trust card, or when you went elsewhere, the new chat
  // isn't the selected one. Its snapshot may be yet to come; that fills the
  // transcript, not the box.
  final chat = daemon.chats[started];
  if (chat == null) return;
  chat.draft.text.text = shared
      ? 'Help me write a new skill shared by every agent that reads '
            '.agents/skills. First ask me what it should do, then write '
            '.agents/skills/<name>/SKILL.md in this folder: a short '
            'lowercase name with hyphens, the folder named the same, and '
            'the file starting with front matter that has `name` and '
            '`description` (what it does and when to use it), so every agent '
            'that reads .agents/skills can use it. Use the skill-creator '
            'skill if you have it.'
      : 'Help me write a new $title skill. First ask me what it '
            'should do and whether it is for this project (.claude/skills) '
            'or for me everywhere (~/.claude/skills), then write its '
            'SKILL.md. Use the skill-creator skill if you have it.';
}
