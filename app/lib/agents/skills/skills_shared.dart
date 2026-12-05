import 'package:nushi/agents/agents.dart';
import 'package:nushi/agents/skills/skills_list.dart';
import 'package:nushi/agents/skills/skills_rows.dart';
import 'package:nushi/controls/folder_button.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/settings/settings_rows.dart';
import 'package:nushi/text/plain_text.dart';
import 'package:nushi/theme/theme.dart';

/// Asks to move skill [s]'s folder to the Trash ([more], a paragraph
/// after where it is: what else goes), then has the daemon move it.
Future<void> deleteSkill(
  BuildContext context,
  SkillsList list,
  Skill s, {
  String more = '',
}) async {
  final ok = await confirm(
    context,
    'Delete ${s.name}?',
    'Its folder goes to the Trash:\n${tildePath(s.path)}'
        '${more.isEmpty ? '' : '\n\n$more'}',
    'Move to Trash',
    destructive: true,
  );
  if (!ok || !context.mounted) return;
  await tryOrShow(context, () async {
    await list.daemon.client.trashSkill(
      TrashSkillRequest(folder: list.folder, path: s.path, agent: list.agent),
    );
    await list.changed();
  });
}

/// The shared skills (ADR 0052): the project's .agents/skills (here and in
/// the folders above it) and yours in ~/.agents/skills, which several
/// agents read. Each row names the agents that load it; its switch is the
/// picked agent's, by that agent's own means.
class SharedGroup extends StatelessWidget {
  const new(this.list, this.skills, {super.key});

  final SkillsList list;
  final List<Skill> skills;

  @override
  Widget build(BuildContext context) {
    final title = agentTitle(list.agent);
    final link = list.list.readsShared
        ? ''
        : ' $title doesn’t read .agents/skills yet: link a skill.';
    return SettingsGroup(
      title: 'Shared',
      // The project's .agents/skills and ~/.agents/skills.
      about: 'In .agents/skills, which several agents read.$link',
      empty: 'None',
      children: [for (final s in skills) skillRow(_SharedRow(list, s))],
    );
  }
}

class _SharedRow extends StatelessWidget {
  const new(this.list, this.skill);

  final SkillsList list;
  final Skill skill;

  SkillAgent? get _mine =>
      skill.agents.where((a) => a.agent == list.agent).firstOrNull;

  Future<void> _delete(BuildContext context) async {
    final losing = andList([for (final a in skill.agents) agentTitle(a.agent)]);
    final links = [
      for (final a in skill.agents)
        if (a.via.isNotEmpty)
          '${agentTitle(a.agent)}’s link ${tildePath(a.via)}',
    ];
    await deleteSkill(
      context,
      list,
      skill,
      more:
          '${losing.isEmpty ? 'No agent loads it here.' : '$losing lose it.'}'
          '${links.isEmpty ? '' : '\n${andList(links)} go too.'}',
    );
  }

  Future<void> _link(BuildContext context) async {
    final title = agentTitle(list.agent);
    final at = skill.everywhere
        ? 'your skills folder'
        : '.claude/skills beside the .agents holding it';
    final ok = await confirm(
      context,
      'Link ${skill.name} for $title?',
      '$title doesn’t read .agents/skills yet. Nushi makes a link to the '
          'skill in $at, so $title loads it too; the skill stays where it is.',
      'Link',
    );
    if (!ok || !context.mounted) return;
    await tryOrShow(context, () async {
      await list.daemon.client.linkSkill(
        LinkSkillRequest(
          folder: list.folder,
          path: skill.path,
          agent: list.agent,
        ),
      );
      await list.changed();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final muted = theme.ui(theme.t.textMuted, size: 11);
    final mine = _mine;
    final title = agentTitle(list.agent);
    final notes = [
      for (final a in skill.agents)
        if (a.state == 'off')
          'Off for ${agentTitle(a.agent)}'
        else if (a.state == 'untrusted')
          '${agentTitle(a.agent)} loads it once the folder is trusted',
    ];
    final names = [
      for (final a in skill.agents)
        agentTitle(a.agent) + (a.via.isEmpty ? '' : ' (linked)'),
    ];
    final canLink = mine == null && !list.list.readsShared;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              skillNamed(
                context,
                skill.name,
                skill.description,
                off: mine == null || mine.state != 'on',
                after: [
                  const SizedBox(width: 8),
                  if (skill.everywhere) Text('~/.agents/skills', style: muted),
                  if (skill.linked.isNotEmpty)
                    tooltip(
                      context,
                      'A link to ${skill.linked}',
                      Text(' linked', style: muted),
                    ),
                ],
              ),
              Text(
                [
                  if (names.isEmpty)
                    'No agent loads it here'
                  else
                    names.join(', '),
                  ...notes,
                ].join('\n'),
                style: muted,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        skillTokens(context, skill, muted),
        if (mine == null)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: _why(
              context,
              canLink ? skill.linkWhy : '',
              Text(
                canLink ? 'Not read by $title' : 'Not read by $title here',
                style: muted,
              ),
            ),
          )
        else if (mine.state == 'untrusted')
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: tooltip(
              context,
              '$title loads a folder’s skills only once you trust the '
              'folder in $title.',
              Text('Loads once the folder is trusted', style: muted),
            ),
          )
        else
          SkillSwitch(
            on: mine.state != 'off',
            where: 'for $title',
            why: switchWhy(list, mine.setIn),
            onChanged: ({required on}) => setSkillOn(list, skill, on: on),
          ),
        skillMenu(skill, [
          // The daemon says what it would refuse to link or to move to the
          // Trash (a file; for a link, one in a group too), and since API
          // 162 why: a refused row shows off, its reason as its tooltip.
          // One an older daemon refuses unsaid is left out.
          if (canLink && (!skill.noLink || skill.linkWhy.isNotEmpty))
            MenuEntry(
              'Link for $title…',
              tooltip: skill.noLink ? skill.linkWhy : '',
              onPick: skill.noLink ? null : () => _link(context),
              guard: ('skill', skill.path),
              running: 'Linking ${skill.name}…',
            ),
          if (!skill.noTrash || skill.trashWhy.isNotEmpty)
            MenuEntry(
              'Delete…',
              tooltip: skill.noTrash ? skill.trashWhy : '',
              onPick: skill.noTrash ? null : () => _delete(context),
              guard: ('skill', skill.path),
              running: 'Deleting ${skill.name}…',
            ),
        ]),
      ],
    );
  }
}

/// [child] with [why] as its tooltip, or alone when there is none (a
/// daemon before API 162 gives no reason).
Widget _why(BuildContext context, String why, Widget child) =>
    why.isEmpty ? child : tooltip(context, why, child);
