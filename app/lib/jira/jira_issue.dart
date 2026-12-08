import 'dart:async';

import 'package:nushi/agents/agent_mark.dart';
import 'package:nushi/agents/agents.dart';
import 'package:nushi/chats/new_chat.dart';
import 'package:nushi/controls/folder_button.dart';
import 'package:nushi/controls/loading.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/comment_box.dart';
import 'package:nushi/github/pulls/pull_polls.dart';
import 'package:nushi/jira/jira_issue_parts.dart';
import 'package:nushi/jira/jira_work.dart';
import 'package:nushi/markdown/markdown.dart';
import 'package:nushi/motion/motion.dart' show Waits;
import 'package:nushi/settings/history_table.dart' show diskSize;
import 'package:nushi/text/clock.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/copy_selection_area.dart';
import 'package:nushi/web/web_page.dart' show openLinkOrSay;

/// How often the issue shown is asked for again.
const issuePoll = Duration(seconds: 60);

/// An issue whole: its header (key, type, status with its moves,
/// priority, assignee), its text and comments as Markdown, subtasks,
/// parent, links, attachments, remote links, and a box to comment in.
class JiraIssuePane extends StatefulWidget {
  const new({
    required this.daemon,
    required this.site,
    required this.issueKey,
    required this.onOpen,
    super.key,
  });

  final Daemon daemon;
  final String site;
  final String issueKey;

  /// Shows another issue (a subtask, a link) in its place.
  final void Function(String key) onOpen;

  @override
  State<JiraIssuePane> createState() => _JiraIssuePaneState();
}

class _JiraIssuePaneState extends State<JiraIssuePane> {
  JiraIssue? _issue;
  List<JiraWrite> _writes = const []; // what agents wrote through their tools
  String? _error;
  ViewPoll? _poll;

  /// When Jira said what shows, while it's what the daemon kept from last
  /// time; [_refreshing] while Jira is asked.
  DateTime? _cachedAt;
  bool _refreshing = true;

  /// Whether a Refresh the user asked for holds [_refreshing] its least
  /// time ([_refresh]).
  bool _holding = false;

  /// When Jira last answered, and whether the quiet poll after it failed:
  /// what shows is then that answer, "as of" its time (ADR 0046).
  DateTime? _okAt;
  bool _failed = false;

  /// The newest [_load]'s number: an older answer (a poll overtaken by the
  /// reload after a post) is dropped.
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_showKept());
    unawaited(_load());
    _poll = viewPoll(() => issuePoll, () => unawaited(_load(quiet: true)));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    final n = ++_asked;
    try {
      final r = await widget.daemon.client.getJiraIssue(
        GetJiraIssueRequest(site: widget.site, key: widget.issueKey),
      );
      if (mounted && n == _asked) {
        setState(() {
          _issue = r.issue;
          _writes = r.agentWrites;
          _error = null;
          _cachedAt = null;
          _okAt = clock();
          _failed = false;
        });
      }
    } on Object catch (e) {
      if (mounted && n == _asked && quiet) {
        setState(() {
          _cachedAt ??= _okAt;
          _failed = _cachedAt != null;
        });
      } else if (mounted && n == _asked) {
        setState(() => _error = errorText(e));
      }
    } finally {
      // A Refresh the user asked for keeps it a moment longer (_refresh).
      if (mounted && n == _asked && !_holding) {
        setState(() => _refreshing = false);
      }
    }
  }

  /// Refresh: asked now, the line saying so ("refreshing") until Jira
  /// answers, and for [Waits.refreshShown] at least, so one that changed
  /// nothing still shows it ran (docs/design.md's Waits).
  Future<void> _refresh() async {
    final n = _asked + 1;
    setState(() => _refreshing = _holding = true);
    await Future.wait([_load(), Future<void>.delayed(Waits.refreshShown)]);
    _holding = false;
    // Not when a later load is the one showing.
    if (mounted && n == _asked) setState(() => _refreshing = false);
  }

  /// Shows the issue as the daemon kept it from last time, until Jira
  /// answers.
  Future<void> _showKept() async {
    try {
      final r = await widget.daemon.client.getJiraIssue(
        GetJiraIssueRequest(
          site: widget.site,
          key: widget.issueKey,
          cached: true,
        ),
      );
      if (!mounted || _issue != null || r.atMs == 0) return;
      setState(() {
        _issue = r.issue;
        _writes = r.agentWrites;
        _cachedAt = DateTime.fromMillisecondsSinceEpoch(r.atMs.toInt());
      });
    } on Object {
      // Nothing kept: Jira's answer decides.
    }
  }

  /// Whose a write was: the agent's, in which chat (if Nushi still has it).
  String _byAgent(JiraWrite w) {
    final chat = widget.daemon.chats[w.chat];
    final where = chat == null || chat.title.isEmpty
        ? ''
        : ' in “${chat.title}”';
    return 'by ${agentTitle(w.agent)}$where';
  }

  Future<void> _comment(String markdown) async {
    await widget.daemon.client.addJiraComment(
      AddJiraCommentRequest(
        site: widget.site,
        key: widget.issueKey,
        markdown: markdown,
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final i = _issue;
    if (i == null) {
      return Center(
        child: LoadingText('Loading ${widget.issueKey}…', error: _error),
      );
    }
    final now = clock();
    String age(int ms) => agoAt(ms, now);

    final images = jiraImages(widget.daemon.client, widget.site);
    Widget section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: theme.ui(t.textSecondary, weight: FontWeight.w600, size: 12),
          ),
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
    final kept = updatedLine(_cachedAt, loading: _refreshing, failed: _failed);
    return CopySelectionArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        children: [
          if (_cachedAt != null && kept != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _error == null
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: updatedText(
                        context,
                        kept,
                        failed: _failed && !_refreshing,
                      ),
                    )
                  : Text(
                      [kept, ?_error].join('\n'),
                      style: theme.ui(t.crashed, size: 12),
                    ),
            ),
          _header(theme, i),
          const SizedBox(height: 6),
          Text(
            i.summary,
            // design: off the type scale, to move to a step
            style: theme.ui(t.text, size: 18, weight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            [
              if (i.reporter.isNotEmpty) 'Reported by ${i.reporter}',
              if (i.created > 0) age(i.created.toInt()),
              if (i.updated > 0) 'updated ${age(i.updated.toInt())}',
            ].join(', '),
            style: theme.ui(t.textMuted, size: 12),
          ),
          // A line of their own: run into the meta line's commas, where it
          // ended and the labels began couldn't be told.
          if (i.labels.isNotEmpty)
            Text(
              'Labels: ${i.labels.join(', ')}',
              style: theme.ui(t.textMuted, size: 12),
            ),
          if (i.hasParent())
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _Ref(i.parent, prefix: 'Parent', onOpen: widget.onOpen),
            ),
          section('Description', [
            if (i.description.isEmpty)
              Text('No description', style: theme.ui(t.textMuted))
            else
              AgentMarkdown(i.description, images: images),
          ]),
          if (i.acceptanceCriteria.isNotEmpty)
            section('Acceptance criteria', [
              AgentMarkdown(i.acceptanceCriteria, images: images),
            ]),
          if (i.subtasks.isNotEmpty)
            section('Subtasks', [
              for (final s in i.subtasks) _Ref(s, onOpen: widget.onOpen),
            ]),
          if (i.links.isNotEmpty)
            section('Links', [
              for (final l in i.links)
                _Ref(l.issue, prefix: l.relation, onOpen: widget.onOpen),
            ]),
          if (i.attachments.isNotEmpty)
            section('Attachments', [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final a in i.attachments)
                    if (a.mimeType.startsWith('image/'))
                      AttachmentImage(
                        widget.daemon.client,
                        widget.site,
                        a.id,
                        size: 96,
                      )
                    else
                      Text(
                        '${a.name}, ${diskSize(a.size.toInt())}',
                        style: theme.ui(t.text, size: 12),
                      ),
                ],
              ),
            ]),
          if (i.remoteLinks.isNotEmpty)
            section('Remote links', [
              for (final r in i.remoteLinks)
                Align(
                  alignment: Alignment.centerLeft,
                  child: LinkText(
                    r.title.isEmpty ? r.url : r.title,
                    tooltip: r.url,
                    onTap: switch (webLink(r.url)) {
                      final u? => () => openLinkOrSay(context, u),
                      null => null,
                    },
                  ),
                ),
            ]),
          ListenableBuilder(
            listenable: widget.daemon,
            builder: (context, _) {
              final chats = chatsOn(widget.daemon, widget.site, i.key);
              return chats.isEmpty
                  ? const SizedBox.shrink()
                  : section('Chats', [
                      for (final c in chats)
                        Tap(
                          onTap: () => widget.daemon.select(c.id),
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              AgentMark(c.agent),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  c.shownTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.ui(t.text),
                                ),
                              ),
                              Text(
                                age(c.created.millisecondsSinceEpoch),
                                style: theme.ui(t.textMuted, size: 12),
                              ),
                            ],
                          ),
                        ),
                    ]);
            },
          ),
          if (_writes.where((w) => w.kind == 'move').toList() case final moves
              when moves.isNotEmpty)
            section('Moved by agents', [
              for (final w in moves)
                Text(
                  'To ${w.to}, ${age(w.at.toInt())}, ${_byAgent(w)}',
                  style: theme.ui(t.textSecondary, size: 12),
                ),
            ]),
          section('Comments', [
            for (final c in i.comments)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        c.author,
                        age(c.created.toInt()),
                        if (_writes
                                .where(
                                  (w) =>
                                      w.kind == 'comment' && w.comment == c.id,
                                )
                                .firstOrNull
                            case final w?)
                          _byAgent(w),
                      ].join(', '),
                      style: theme.ui(t.textMuted, size: 12),
                    ),
                    AgentMarkdown(c.body, images: images),
                  ],
                ),
              ),
            CommentBox(
              draft: 'jira ${widget.site} ${widget.issueKey} comment',
              onPost: _comment,
              primary: true,
            ),
          ]),
        ],
      ),
    );
  }

  Widget _header(NushiTheme theme, JiraIssue i) {
    final t = theme.t;
    final dim = theme.ui(t.textSecondary, size: 12);
    return Row(
      children: [
        Text(i.key, style: theme.code(t.textSecondary, size: 12)),
        const SizedBox(width: 10),
        Text(i.type, style: dim),
        const SizedBox(width: 10),
        StatusMenu(
          i,
          load: () => issueMoves(
            context,
            widget.daemon,
            widget.site,
            i,
            onMoved: _load,
          ),
        ),
        if (i.priority.isNotEmpty) ...[
          const SizedBox(width: 10),
          Text(i.priority, style: dim),
        ],
        const SizedBox(width: 10),
        Text(i.assignee.isEmpty ? 'Unassigned' : i.assignee, style: dim),
        const Spacer(),
        MenuButton(
          label: 'Start work',
          entries: folderEntries(
            widget.daemon,
            onPick: (f) =>
                startWorkOn(context, widget.daemon, .jira(widget.site, i), f),
          ),
        ),
        const SizedBox(width: 6),
        IconTap(Icons.refresh, tooltip: 'Refresh', onTap: _refresh),
        IconTap(
          Icons.open_in_new,
          tooltip: 'Open in the browser',
          onTap: webLink(i.url) == null
              ? null
              : () => openLinkOrSay(context, webLink(i.url)!),
        ),
      ],
    );
  }
}

/// Another issue: its key, summary and status; a click shows it.
class _Ref extends StatelessWidget {
  const new(this.ref, {required this.onOpen, this.prefix = ''});

  final JiraIssueRef ref;
  final String prefix;
  final void Function(String key) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    return Tap(
      onTap: () => onOpen(ref.key),
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
      child: Row(
        children: [
          if (prefix.isNotEmpty) ...[
            Text(prefix, style: theme.ui(t.textMuted, size: 12)),
            const SizedBox(width: 8),
          ],
          Text(ref.key, style: theme.code(t.link, size: 12)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              ref.summary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.ui(t.text),
            ),
          ),
          Text(ref.status, style: theme.ui(t.textMuted, size: 12)),
        ],
      ),
    );
  }
}
