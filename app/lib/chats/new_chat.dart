import 'dart:async';
import 'dart:math';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:nushi/agents/agent_mark.dart';
import 'package:nushi/agents/agents.dart';
import 'package:nushi/chats/open_session.dart';
import 'package:nushi/chats/sign_in.dart';
import 'package:nushi/controls/folder_button.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/jira/issue_picker.dart';
import 'package:nushi/jira/new_chat_issue.dart';
import 'package:nushi/keys/keys.dart';
import 'package:nushi/native/back_swipe.dart';
import 'package:nushi/theme/theme.dart';

/// ⌘N: a new chat, as the sidebar's button starts one.
const newChatKey = Cmd(LogicalKeyboardKey.keyN, id: 'newChat');

/// Asks which agent a new chat in [folder] ('' for none) runs, then
/// starts it there; or, a step further, opens one of the agent's sessions
/// that isn't a chat (started in a terminal). It can take a Jira issue
/// (picked already, as [issue], or in it: IssuePicker), which turns on a
/// worktree on the issue's branch. Every way to start a chat comes through
/// here.
Future<void> newChat(
  BuildContext context,
  Daemon daemon,
  String folder, {
  IssueChat? issue,
}) async {
  if (daemon.starting != null) return;
  listAgents(daemon.client).ignore(); // as they are now, while it shows
  final pick = await showDialog<(String, FoundSession?, IssueChat?)>(
    context: context,
    builder: (_) => _NewChat(daemon, folder, issue),
  );
  if (pick == null || !context.mounted) return;
  final (agent, session, picked) = pick;
  if (agent.isEmpty || knownAgents[agent]?.ready == false) {
    daemon.openSettings(section: SettingsSection.agents);
  } else if (session == null) {
    // An agent that isn't signed in offers to sign in, and starts again.
    await startSigningIn(context, daemon, () async {
      final id = await daemon.startChat(folder, agent, issue: picked);
      if ((daemon.chats[id], picked) case (final chat?, final issue?)) {
        putIssueLink(chat, issue); // the start's, once (docs/jira.md)
      }
    });
  } else if (await mayOpen(context, session) && context.mounted) {
    await startSigningIn(
      context,
      daemon,
      () => daemon.openSession(folder, agent, session),
    );
  }
}

/// Starts work on [issue] in [folder] (one to choose, when null): the New
/// chat dialog with it picked, a worktree on its branch (a GitHub pull
/// request's head, which the daemon fetches). Start work on a Jira issue
/// or a GitHub item comes through here.
Future<void> startWorkOn(
  BuildContext context,
  Daemon daemon,
  IssueChat issue,
  String? folder,
) async {
  final f = folder ?? await getDirectoryPath(confirmButtonText: 'Choose');
  if (f == null || !context.mounted) return;
  await newChat(context, daemon, f, issue: issue);
}

/// The agents installed, the last one used selected (one that isn't
/// ready, or whose last start failed, shows dimmed and isn't, unless none
/// is): Enter starts it, a click, or a digit, starts another; the arrows
/// move. One that isn't ready goes to Settings › Agents instead. → (or
/// the selected row's "Sessions →", shown unless the agent was found not
/// to list them) lists the selected agent's sessions instead
/// (SessionList), ← comes back. Under them, the issue (IssueLines): I, or
/// ⌘V with an issue's link, picks one (IssuePicker).
class _NewChat extends StatefulWidget {
  const new(this.daemon, this.folder, this.issue);

  final Daemon daemon;
  final String folder;
  final IssueChat? issue;

  @override
  State<_NewChat> createState() => _NewChatState();
}

class _NewChatState extends State<_NewChat> {
  List<String> get _agents => [
    for (final a in knownAgents.values)
      if (a.path.isNotEmpty) a.name,
  ];
  late int _at = () {
    final agents = _agents;
    return max(0, agents.indexOf(defaultAgent(widget.daemon, agents)));
  }();

  /// The agent whose sessions show, once → was pressed.
  String? _sessionsOf;
  final _focus = FocusNode();

  /// The selected row's, to keep it in view on a short window.
  final GlobalKey _selectedRow = GlobalKey(debugLabel: 'new chat selected');

  /// Selects the row [to], scrolling it into view.
  void _move(int to) {
    final down = to > _at;
    setState(() => _at = to);
    revealRow(_selectedRow, down: down);
  }

  late IssueChat? _issue = widget.issue;

  /// The sites added; none, and the dialog offers no issue.
  List<JiraSite> _sites = const [];

  /// While the issue picker shows: what its field started with.
  String? _picking;
  bool _editingBranch = false;

  @override
  void initState() {
    super.initState();
    unawaited(_listSites());
  }

  Future<void> _listSites() async {
    try {
      final r = await widget.daemon.client.listJiraSites(
        ListJiraSitesRequest(),
      );
      if (mounted) setState(() => _sites = r.sites);
    } on Object {
      // No Jira for now: the dialog offers no issue.
    }
  }

  void _start(int i) => Navigator.pop(context, (_agents[i], null, _issue));

  void _sessions(bool show) {
    if (show && knownAgents[_agents[_at]]?.ready == false) return _start(_at);
    setState(() => _sessionsOf = show ? _agents[_at] : null);
    if (!show) _focus.requestFocus();
  }

  bool get _offersIssue => _sites.isNotEmpty || _issue != null;

  void _pickIssue([String text = '']) {
    if (_offersIssue) setState(() => _picking = text);
  }

  void _picked(FoundJiraIssue? f) {
    setState(() {
      if (f != null) _issue = IssueChat.jira(f.site, f.issue);
      _picking = null;
    });
    _focus.requestFocus();
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text != null && mounted) _pickIssue(text.trim());
  }

  void _branch(String? branch) {
    setState(() {
      if (branch != null && branch.isNotEmpty) _issue!.branch = branch;
      _editingBranch = false;
    });
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent || _editingBranch) {
      return KeyEventResult.ignored; // the branch's field has the keys
    }
    final n = _agents.length;
    final issue = _issue;
    final worktree = issue != null && widget.folder.isNotEmpty;
    final digit = int.tryParse(e.character ?? '') ?? 0;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _move((_at + 1) % n);
      case LogicalKeyboardKey.arrowUp:
        _move((_at - 1 + n) % n);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        _start(_at);
      case LogicalKeyboardKey.arrowRight when issue == null:
        _sessions(true);
      case LogicalKeyboardKey.keyV when cmdPressed():
        unawaited(_paste());
      case LogicalKeyboardKey.keyI when _offersIssue && barePressed():
        _pickIssue();
      case LogicalKeyboardKey.backspace || LogicalKeyboardKey.delete
          when issue != null:
        setState(() => _issue = null);
      case LogicalKeyboardKey.keyW when worktree && barePressed():
        setState(() => issue.worktree = !issue.worktree);
      case LogicalKeyboardKey.keyB
          when worktree &&
              issue.worktree &&
              issue.github?.pull != true &&
              barePressed():
        setState(() => _editingBranch = true);
      case _ when digit >= 1 && digit <= n && digit <= 9:
        _start(digit - 1);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: agentList, // found again as the dialog opened
    builder: (context, _, _) => _dialog(context),
  );

  Widget _dialog(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final folder = widget.folder;
    final agent = _sessionsOf;
    final agents = _agents;
    final issue = _issue;
    _at = min(_at, max(0, agents.length - 1));
    return Dialog(
      child: SizedBox(
        width: agent != null || _picking != null
            ? 440
            : _offersIssue
            ? 360
            : 300,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: _picking != null
              ? BackSwipe(
                  onBack: () => _picked(null),
                  child: IssuePicker(
                    daemon: widget.daemon,
                    sites: _sites,
                    text: _picking!,
                    onPick: _picked,
                    onBack: () => _picked(null),
                  ),
                )
              : agent != null
              ? BackSwipe(
                  onBack: () => _sessions(false),
                  child: SessionList(
                    daemon: widget.daemon,
                    agent: agent,
                    folder: folder,
                    onOpen: (s) => Navigator.pop(context, (agent, s, null)),
                    onBack: () => _sessions(false),
                  ),
                )
              : Focus(
                  focusNode: _focus,
                  autofocus: true,
                  onKeyEvent: agents.isEmpty ? null : _key,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                        child: Text(
                          [
                            if (issue case final i?)
                              'Chat on ${i.key}'
                            else
                              'New chat',
                            if (folder.isNotEmpty)
                              'in ${folderParts(folder).$1}',
                          ].join(' '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.ui(t.text, weight: FontWeight.w600),
                        ),
                      ),
                      if (agents.isNotEmpty)
                        Flexible(
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final (i, name) in agents.indexed)
                                  _row(theme, t, i, name),
                              ],
                            ),
                          ),
                        ),
                      if (agents.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                          child: AgentsLine(
                            'No agents found. ',
                            onTap: () =>
                                Navigator.pop(context, ('', null, null)),
                          ),
                        ),
                      if (_offersIssue) ...[
                        const Divider(height: 9),
                        IssueLines(
                          issue: issue,
                          inFolder: folder.isNotEmpty,
                          editingBranch: _editingBranch,
                          onPick: _pickIssue,
                          onClear: () => setState(() => _issue = null),
                          onWorktree: () => setState(() {
                            issue!.worktree = !issue.worktree;
                          }),
                          onEditBranch: () =>
                              setState(() => _editingBranch = true),
                          onBranch: _branch,
                        ),
                      ],
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _row(NushiTheme theme, Tokens t, int i, String name) {
    final a = knownAgents[name]!;
    final failed = widget.daemon.cantStart[name];
    final why = !a.ready ? a.problem : failed;
    final color = why == null ? t.text : t.textMuted;
    return Tap(
      key: i == _at ? _selectedRow : null,
      onTap: () => _start(i),
      selected: i == _at,
      tooltip: why ?? '', // the whole why, should two lines not hold it
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      child: Row(
        children: [
          AgentMark(
            name,
            size: 18,
            ink: t.text,
            color: why == null ? null : t.textMuted,
          ),
          const SizedBox(width: 10),
          Text(agentTitle(name), style: theme.ui(color)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              why ?? '',
              maxLines: 2, // a failed start's why is the user's to read
              overflow: TextOverflow.ellipsis,
              style: theme.ui(t.textMuted, size: 11.5),
            ),
          ),
          const SizedBox(width: 8), // a cut why clear of what follows
          // The highlighted agent's sessions, by → or here.
          if (i == _at &&
              a.ready &&
              _issue == null &&
              !cantListSessions.contains(name)) ...[
            LinkText(
              'Sessions',
              size: 11.5,
              tooltip: "${agentTitle(name)} sessions that aren't chats (→)",
              onTap: () => _sessions(true),
            ),
            keyHint(context, ' →'),
            const SizedBox(width: 10),
          ],
          if (i < 9) keyHint(context, '${i + 1}'),
        ],
      ),
    );
  }
}

/// "[before]Settings › Agents" with the second part a link, for when no
/// agent can start yet.
class AgentsLine extends StatelessWidget {
  const new(this.before, {required this.onTap, super.key});

  final String before;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(before, style: theme.ui(t.textMuted)),
        LinkText('Settings › Agents', onTap: onTap),
      ],
    );
  }
}
