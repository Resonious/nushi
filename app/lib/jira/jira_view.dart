import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:nushi/controls/loading.dart';
import 'package:nushi/controls/picked_list.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/pulls/pull_polls.dart';
import 'package:nushi/jira/jira_issue.dart';
import 'package:nushi/jira/jira_people.dart';
import 'package:nushi/jira/jira_place.dart';
import 'package:nushi/jira/jira_sources.dart';
import 'package:nushi/jira/jira_tasks.dart';
import 'package:nushi/jira/jira_view_parts.dart';
import 'package:nushi/keys/keys.dart';
import 'package:nushi/native/back_swipe.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/text/clock.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/window/token_notices.dart';
import 'package:nushi/window/top_notices.dart';

/// ⌘J shows Jira in place of the chat, and back.
const jiraKey = Cmd(LogicalKeyboardKey.keyJ, id: 'jira');

/// How often the open list is asked for again while the view shows.
const jiraPoll = Duration(minutes: 1);

/// What the view had last: the site (the one used last, kept), and while
/// the app runs every site's issues instead ([_all]), the list, the JQL
/// typed, the row picked and the issue whose details show (each with its
/// site): kept whatever the list holds, so an issue opened from a chat, a
/// subtask or one moved to Done stays open as the list is asked again.
String? get _site => lastJiraSite.value;
set _site(String? site) => lastJiraSite.value = site;
bool _all = false;
JiraList _list = const MyIssues();
String _jql = '';
IssueId? _picked;
IssueId? _details;

/// Forgets what the view had (tests start afresh).
@visibleForTesting
void forgetJiraView() {
  _all = false;
  _list = const MyIssues();
  _jql = '';
  _picked = null;
  _details = null;
}

/// Shows [key], an issue of [site], in the Jira view: its details.
void showIssue(Daemon daemon, String site, String key) {
  _site = site;
  _all = false;
  _details = _picked = (site: site, key: key);
  daemon.go(const JiraPlace());
}

/// Jira in the app, in the chat's place as the MCP view is (the sidebar of
/// chats stays): a task list, as Orca's task drawer (TaskList), of my
/// open issues (on a site, or every site), the active sprint of a board,
/// a saved search or JQL; a row's details (JiraIssuePane) in the list's
/// place. Keys: ↑↓ (or j k) pick, ⏎ the details, ⌘⏎ Start work, ⌘R asks
/// again, ⌥⌘1–9 a list, / the JQL, Esc back to the list, then closes.
class JiraView extends StatefulWidget {
  const new(this.daemon, {super.key});

  final Daemon daemon;

  @override
  State<JiraView> createState() => _JiraViewState();
}

class _JiraViewState extends State<JiraView> with PickedList<JiraView, Task> {
  List<JiraSite>? _sites;
  List<Task> _tasks = const [];
  String _sprint = '';
  String? _error;
  ViewPoll? _poll;
  final _jqlFocus = FocusNode(debugLabel: 'jql');
  final _jqlText = TextEditingController(text: _jql);

  @override
  Daemon get daemon => widget.daemon;

  @override
  String get listName => 'jira';

  @override
  List<Task> get keyRows => _visible;

  @override
  bool isPicked(Task row) => idOf(row) == _picked;

  @override
  void pick(Task row) => _picked = idOf(row);

  @override
  bool get detailsOpen => _details != null;

  JiraSite? get _siteNow {
    final sites = _sites ?? const <JiraSite>[];
    return sites.where((s) => s.id == _site).firstOrNull ?? sites.firstOrNull;
  }

  /// Every site's issues show: only my open ones, the one list they share.
  bool get _every => _all && (_sites?.length ?? 0) > 1;

  /// Where the list's groups are remembered: the site, or `*` for all.
  String get _place => _every ? '*' : _siteNow?.id ?? '';

  /// Whose issues show: everyone's in Mine and every site's list, else as
  /// picked for the site and list.
  Assignee get _assignee => switch (_siteNow) {
    final site? when _list is! MyIssues && !_every => assigneeAt(
      filterPlace(site, _list),
    ),
    _ => const .everyone(),
  };

  /// The rows the filter leaves.
  List<Task> get _filtered {
    final (who, site) = (_assignee, _siteNow);
    return who.everyone || site == null
        ? _tasks
        : [
            for (final x in _tasks)
              if (who.shows(x.issue, site)) x,
          ];
  }

  /// The rows the keys move through (not in collapsed groups).
  List<Task> get _visible => visibleTasks(_filtered, _place);

  @override
  void initState() {
    super.initState();
    // What showed as the app last quit, once a run (jira_place.dart).
    if (keptJiraView(_kept) case final kept?) {
      _all = kept.all;
      _list = kept.list;
      _jql = kept.jql;
      _picked = kept.picked;
      _details = kept.page;
    }
    unawaited(loadSources());
    _poll = viewPoll(
      () => jiraPoll,
      () => unawaited(_load(quiet: true)),
      hidden: () => _details != null, // the issue's pane polls instead
    );
    jiraCollapsed.addListener(_keepVisible);
    jiraAssignee.addListener(_keepVisible);
  }

  /// A group collapsed over the selected row: the selection moves to the
  /// next row shown (or the last).
  void _keepVisible() {
    final visible = _visible;
    if (!mounted || visible.any((x) => idOf(x) == _picked)) return;
    final all = grouped(_tasks, _place);
    final at = all.indexWhere((x) => idOf(x) == _picked);
    // A row the filter hid: the first shown.
    if (!_filtered.any((x) => idOf(x) == _picked)) {
      setState(() => _picked = visible.map(idOf).firstOrNull);
      return;
    }
    setState(() {
      _picked =
          all.skip(at + 1).where(visible.contains).map(idOf).firstOrNull ??
          visible.map(idOf).lastOrNull;
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    jiraCollapsed.removeListener(_keepVisible);
    jiraAssignee.removeListener(_keepVisible);
    _jqlFocus.dispose();
    _jqlText.dispose();
    super.dispose();
  }

  // Settings opens over the view (ADR 0087), where a site can be added or
  // its token allowed: the sites are read again when it shuts.
  @override
  Future<void> loadSources() async {
    sourcesAgain.cancel();
    try {
      final r = await widget.daemon.client.listJiraSites(
        ListJiraSitesRequest(),
      );
      if (!mounted) return;
      setState(() => _sites = r.sites);
      _site = _siteNow?.id;
      await _load();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _sites = const [];
          _error = errorText(e);
        });
        sourcesAgain.failed(e);
      }
    }
  }

  /// Asks for the list again; [quiet] keeps what shows until it answers
  /// (the poll), and an error then leaves the list as it was. Another
  /// list than the one shown shows what the daemon kept of it meanwhile.
  Future<void> _load({bool quiet = false}) async {
    final site = _siteNow;
    if (_list case final Saved s when site == null || !s.on(site)) {
      _list = const MyIssues(); // a search removed, or another site's
    }
    if (_every) _list = const MyIssues();
    // Nothing to ask yet: the line above the list says what to do.
    if (site == null ||
        _list is Jql && _jql.isEmpty ||
        _list is Sprint && site.board == 0) {
      asked++; // a list still asked for is no longer wanted
      setState(() {
        _tasks = const [];
        _error = null;
        shown = cachedAt = null;
        loading = failed = false;
      });
      return;
    }
    final n = ++asked;
    ListJiraIssuesRequest ask(String id) => switch (_list) {
      MyIssues() => ListJiraIssuesRequest(site: id, list: 'mine'),
      Sprint() => ListJiraIssuesRequest(site: id, list: 'sprint'),
      Jql() => ListJiraIssuesRequest(site: id, jql: _jql),
      Saved(:final jql) => ListJiraIssuesRequest(site: id, jql: jql),
    };

    final on = _every ? [for (final s in _sites!) s.id] : [site.id];
    final key = _listKey(on, ask(on.first));
    if (!quiet) {
      beginLoad(n);
      if (shown != key) unawaited(_showKept(n, key, on, ask));
    }
    final got = await _askEach(on, ask);
    if (n != asked || !mounted) return;
    final failing = {
      for (final (i, r) in got.indexed)
        if (r is! ListJiraIssuesResponse) on[i]: r,
    };
    if (failing.length < on.length) {
      // The sites that answered show; one that didn't keeps its rows when
      // this list is the one shown, and the line names it. A quiet poll
      // adds no line, as one site's doesn't, but the bar says the list
      // couldn't all be refreshed (ADR 0046), and a line already up
      // names the sites failing now.
      final kept = shown == key ? _tasks : const <Task>[];
      final stale = quiet && failing.isNotEmpty;
      setState(() {
        _show(key, on, [
          for (final (i, r) in got.indexed)
            if (r is ListJiraIssuesResponse)
              r
            else
              ListJiraIssuesResponse(
                issues: [
                  for (final t in kept)
                    if (t.site == on[i]) t.issue,
                ],
              ),
        ]);
        if (stale) {
          keepLastAnswer();
          if (_error != null) _error = _whyFailed(failing);
        } else {
          cachedAt = null;
          okAt = clock();
          failed = false;
          _error = _whyFailed(failing);
        }
        loading = false;
      });
      return;
    }
    final e = got.first;
    if (quiet) {
      // The last answer stays, saying it's from then (ADR 0046): only
      // when what shows is this list's (another's time isn't its).
      if (shown == key) setState(keepLastAnswer);
    } else {
      setState(() {
        if (shown != key) {
          _tasks = const [];
          shown = cachedAt = null;
        }
        failed = false;
        _error = on.length == 1 ? errorText(e) : _whyFailed(failing);
      });
    }
    setState(() => loading = false);
  }

  /// Asks each of [on] for its list on its own: each site's answer, or
  /// what it failed with, so one failing site keeps none of the others
  /// from showing.
  Future<List<Object>> _askEach(
    List<String> on,
    ListJiraIssuesRequest Function(String) ask,
  ) => Future.wait([
    for (final id in on)
      widget.daemon.client
          .listJiraIssues(ask(id))
          .then<Object>((r) => r, onError: (Object e) => e),
  ]);

  /// The error line for the sites in [failed], each by its name and why
  /// (null for none). A site the banner above speaks for (it needs Allow…
  /// or a restart) is left to it.
  String? _whyFailed(Map<String, Object> failed) {
    final banner = _siteNow;
    final lines = [
      for (final MapEntry(key: id, value: e) in failed.entries)
        if (id != banner?.id || !banner!.needsOk && !banner.needsRestart)
          '$id: ${errorText(e)}',
    ];
    return lines.isEmpty ? null : lines.join('\n');
  }

  /// A list's key: its sites and what is asked of them.
  static String _listKey(List<String> on, ListJiraIssuesRequest req) =>
      '${on.join(' ')}\n${req.list}\n${req.jql}';

  /// Shows what the daemon kept of the list asked for, until Jira answers.
  Future<void> _showKept(
    int n,
    String key,
    List<String> on,
    ListJiraIssuesRequest Function(String) ask,
  ) async {
    // A site that kept nothing, or failed, adds no rows: Jira's answer
    // decides.
    final got = [
      for (final r in await _askEach(on, (id) => ask(id)..cached = true))
        if (r is ListJiraIssuesResponse) r else ListJiraIssuesResponse(),
    ];
    final at = [
      for (final r in got)
        if (r.atMs > 0) r.atMs.toInt(),
    ];
    // Jira answered first, or nothing was kept.
    if (n != asked || !mounted || !loading || at.isEmpty) return;
    setState(() {
      _show(key, on, got);
      cachedAt = DateTime.fromMillisecondsSinceEpoch(at.reduce(min));
    });
  }

  void _show(String key, List<String> on, List<ListJiraIssuesResponse> got) {
    shown = key;
    _tasks = ordered([
      for (final (i, r) in got.indexed)
        for (final is_ in r.issues) (site: on[i], issue: is_),
    ]);
    _sprint = got.first.sprint;
    // The details stay as they are: the list moves only the row picked.
    if (!_visible.any((t) => idOf(t) == _picked)) {
      _picked = _visible.map(idOf).firstOrNull;
    }
  }

  void _pickList(JiraList list) {
    setState(() {
      _list = list;
      _details = null; // a list asked for shows
    });
    unawaited(_load());
    if (list is Jql) _jqlFocus.requestFocus();
  }

  @override
  void open(Task task) {
    setState(() => _details = _picked = idOf(task));
    viewFocus.requestFocus(); // the list, which had it, goes
  }

  @override
  void back() {
    setState(() {
      // The issue last shown is picked, when the list has it.
      if (_details case final last? when _visible.any((t) => idOf(t) == last)) {
        _picked = last;
      }
      _details = null;
    });
    showList();
  }

  Future<void> _pickBoard(JiraSite site) => tryOrShow(context, () async {
    final r = await widget.daemon.client.listJiraBoards(
      ListJiraBoardsRequest(site: site.id),
    );
    if (!mounted) return;
    final board = await pickBoard(context, r.boards);
    if (board == null) return;
    await widget.daemon.client.setJiraBoard(
      SetJiraBoardRequest(site: site.id, board: board),
    );
    await loadSources();
  });

  Future<void> _saveSearch(JiraSite site) async {
    final n = await askName(context);
    if (n == null || n.isEmpty) return;
    final search = JiraSearch(name: n, jql: _jql);
    final searches = [...site.searches, search];
    if (!mounted) {
      // The view went while the name was asked (a chat picked from the
      // menu bar): saved all the same, with nowhere to say it failed.
      await widget.daemon.client
          .setJiraSearches(
            SetJiraSearchesRequest(site: site.id, searches: searches),
          )
          .then<void>((_) {}, onError: (Object _) {});
      return;
    }
    await _setSearches(site, searches);
    if (mounted) _pickList(Saved(search));
  }

  Future<void> _setSearches(JiraSite site, List<JiraSearch> searches) =>
      tryOrShow(context, () async {
        await widget.daemon.client.setJiraSearches(
          SetJiraSearchesRequest(site: site.id, searches: searches),
        );
        await loadSources();
      });

  /// / the JQL.
  @override
  bool listKey(LogicalKeyboardKey k) {
    if (k != LogicalKeyboardKey.slash || !barePressed(shift: true)) {
      return false;
    }
    _pickList(const Jql());
    return true;
  }

  /// What shows, as `jira_place.dart` keeps it.
  JiraShown get _kept =>
      (all: _all, list: _list, jql: _jql, picked: _picked, page: _details);

  @override
  Widget build(BuildContext context) {
    noteJiraView(_kept); // kept across launches
    final theme = NushiTheme.of(context);
    final sites = _sites;
    final site = _siteNow;
    final details = _details;
    final lists = <JiraList>[
      const MyIssues(),
      if (!_every) ...[
        const Sprint(),
        for (final s in site?.searches ?? const <JiraSearch>[]) Saved(s),
        const Jql(),
      ],
    ];
    return listView(
      refresh: _load,
      more: {
        // ⌥⌘ (Alt on Linux): ⌘1–9 switch chats.
        for (var i = 0; i < lists.length && i < 9; i++)
          altDigitKey(i + 1): () => _pickList(lists[i]),
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          JiraBar(
            sites: sites ?? const [],
            site: _every ? null : site,
            loading: loading,
            updated: cachedAt,
            failed: failed,
            onSite: (id) {
              setState(() {
                _all = id == null;
                if (id != null) _site = id;
                _details = null; // its list shows
              });
              unawaited(_load());
            },
            onRefresh: _load,
            onClose: widget.daemon.back,
          ),
          const BarsRow(),
          Expanded(
            child: sites == null
                ? const SizedBox()
                : site == null
                // With an error, listing the sites failed.
                ? NoSite(widget.daemon, error: _error, onRetry: loadSources)
                : details != null
                ? BackSwipe(
                    onBack: back,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        backBar('The list'),
                        Expanded(
                          child: JiraIssuePane(
                            key: ValueKey('${details.site} ${details.key}'),
                            daemon: widget.daemon,
                            site: details.site,
                            issueKey: details.key,
                            // A subtask or link: of the same site.
                            onOpen: (key) => setState(
                              () => _details = (site: details.site, key: key),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : _lists(theme, site, lists),
          ),
        ],
      ),
    );
  }

  String _sprintLine() =>
      _sprint.isEmpty && !loading ? 'no active sprint' : _sprint;

  Widget _lists(NushiTheme theme, JiraSite site, List<JiraList> lists) {
    final t = theme.t;
    final who = _assignee;
    final rows = _filtered;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TokenNotices(
          needsOk: site.needsOk,
          needsRestart: site.needsRestart,
          problem: site.problem,
          // The button shows it busy and its error (ADR 0153).
          onAllow: () async {
            await widget.daemon.client.allowJiraToken(
              AllowJiraTokenRequest(site: site.id),
            );
            await loadSources();
          },
          onRestart: () async {
            await widget.daemon.restartDaemon();
            if (mounted) await loadSources();
          },
        ),
        JiraSources(
          daemon: widget.daemon,
          site: site,
          lists: lists,
          list: _list,
          sprint: _sprintLine(),
          jql: _jql,
          jqlText: _jqlText,
          jqlFocus: _jqlFocus,
          onPick: _pickList,
          onPickBoard: () => _pickBoard(site),
          onRemoveSearch: (gone) {
            final i = site.searches.indexWhere((s) => Saved(s) == gone);
            unawaited(_setSearches(site, [...site.searches]..removeAt(i)));
          },
          onRunJql: (jql) {
            _jql = jql;
            unawaited(_load());
            listFocus.requestFocus();
          },
          onSave: () => _saveSearch(site),
          filter: _list is MyIssues || _every || _tasks.isEmpty && who.everyone
              ? null
              : AssigneeMenu(
                  site: site,
                  issues: [for (final x in _tasks) x.issue],
                  value: who,
                  onPick: (a) {
                    setAssignee(filterPlace(site, _list), a);
                    setState(() {}); // the rows it leaves
                  },
                ),
        ),
        // The banner above says why, and what to do.
        if (_error case final e?
            when _every || !site.needsOk && !site.needsRestart)
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(e, style: theme.ui(t.crashed, size: 12)),
          ),
        Expanded(
          child: Focus(
            focusNode: listFocus,
            autofocus: true,
            onKeyEvent: onListKey,
            child: _tasks.isEmpty && loading && slow
                ? const RowsLoading()
                : TaskList(
                    daemon: widget.daemon,
                    tasks: rows,
                    place: _place,
                    selected: _picked,
                    sites: _every,
                    people: _list is! MyIssues,
                    onOpen: (task) {
                      listFocus.requestFocus();
                      open(task);
                    },
                    onMoved: _load,
                    selectedRow: selectedRow,
                  ),
          ),
        ),
        if (rows.isEmpty && _error == null && !loading)
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              _list is Jql && _jql.isEmpty
                  ? 'Type JQL, then Enter'
                  : _tasks.isEmpty
                  ? 'Nothing here'
                  : 'Nothing here for ${who.label}',
              style: theme.ui(t.textMuted, size: 12),
            ),
          ),
      ],
    );
  }
}
