import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nushi/controls/loading.dart';
import 'package:nushi/controls/picked_list.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/github_bar.dart';
import 'package:nushi/github/github_filters.dart';
import 'package:nushi/github/github_inbox.dart';
import 'package:nushi/github/github_issue.dart';
import 'package:nushi/github/github_items.dart';
import 'package:nushi/github/github_parts.dart';
import 'package:nushi/github/github_place.dart';
import 'package:nushi/github/pulls/github_pull.dart';
import 'package:nushi/github/pulls/pull_polls.dart';
import 'package:nushi/keys/keys.dart';
import 'package:nushi/native/back_swipe.dart';
import 'package:nushi/run_state.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/text/clock.dart';
import 'package:nushi/window/token_notices.dart';
import 'package:nushi/window/top_notices.dart';

/// ⌘G shows GitHub in place of the chat, and back.
const githubKey = Cmd(LogicalKeyboardKey.keyG, id: 'github');

/// How often the inbox is asked for again while the view shows (a quiet
/// ask: the daemon holds it back while a rate limit runs low).
const githubPoll = Duration(minutes: 1);

/// A pull request or an issue the GitHub view shows the details of: which
/// it is goes with it, so the pane stays one whatever the inbox holds.
typedef GitHubPick = ({GitHubRef ref, bool pull});

/// What the view had last, while the app runs: the host, the item picked,
/// and the one whose details show: kept whatever the inbox holds, so a
/// pull request that leaves Review requested stays a pull request.
String? _host;
GitHubRef? _picked;
GitHubPick? _details;

/// Shows [ref] in the GitHub view: its details (a pull request's when
/// [pull]), whatever the inbox holds.
void showItem(Daemon daemon, GitHubRef ref, {required bool pull}) {
  _host = ref.host;
  _picked = ref;
  _details = (ref: ref, pull: pull);
  daemon.go(const GitHubPlace());
}

/// The cards whose older items show too ("Show"), until Nushi quits or
/// the span or host changes.
final Set<String> _wide = runSet();

/// Forgets what the view had (tests start afresh).
@visibleForTesting
void forgetGitHubView() {
  _host = _picked = null;
  _details = null;
  _wide.clear();
}

/// GitHub in the app, in the chat's place as Jira's view is (the sidebar
/// of chats stays): an inbox of pull requests whose review is asked of me
/// (or my teams too: the section's choice, remembered), mine, and issues
/// assigned to me, on a host, in the repositories of the folders Nushi
/// knows or all; an item's details in the list's place. Keys: ↑↓ (or
/// j k) pick, ⏎ the details, ⌘⏎ Start work, ⌘R asks again, Esc back to
/// the list, then closes.
class GitHubView extends StatefulWidget {
  const new(this.daemon, {super.key});

  final Daemon daemon;

  @override
  State<GitHubView> createState() => _GitHubViewState();
}

class _GitHubViewState extends State<GitHubView>
    with PickedList<GitHubView, GitHubItem> {
  List<GitHubHost>? _hosts;
  List<GitHubRepo> _repos = const [];
  ListGitHubInboxResponse? _inbox;
  String? _error;
  ViewPoll? _poll;

  @override
  Daemon get daemon => widget.daemon;

  @override
  String get listName => 'github';

  @override
  List<GitHubItem> get keyRows => _items;

  @override
  bool isPicked(GitHubItem row) => sameRef(row.ref, _picked);

  @override
  void pick(GitHubItem row) => _picked = row.ref;

  @override
  bool get detailsOpen => _details != null;

  GitHubHost? get _hostNow {
    final hosts = _hosts ?? const <GitHubHost>[];
    return hosts.where((h) => h.host == _host).firstOrNull ??
        hosts.where((h) => h.problem.isEmpty).firstOrNull ??
        hosts.firstOrNull;
  }

  List<String> get _knownRepos => [
    for (final r in _repos)
      if (r.host == _hostNow?.host) r.repo,
  ];

  /// Only the repositories of the folders Nushi knows (remembered).
  bool get _known => githubKnownRepos.value;

  List<Section> get _sections => sectionsOf(_inbox);

  /// The items the keys move through: the open cards'.
  List<GitHubItem> get _items => visibleItems(_sections);

  @override
  void initState() {
    super.initState();
    // What showed as the app last quit, once a run (github_place.dart).
    if (keptGitHubView(_host, _picked, _details) case final kept?) {
      _host = kept.host;
      _picked = kept.picked;
      _details = kept.page;
    }
    unawaited(loadSources());
    _poll = viewPoll(
      () => githubPoll,
      () => unawaited(_load(quiet: true)),
      hidden: () => _details != null, // the details' pane polls instead
    );
  }

  @override
  void dispose() {
    _poll?.cancel();
    _pageRefresh.dispose();
    super.dispose();
  }

  // Settings opens over the view (ADR 0087), where a token can be added or
  // allowed: the hosts are read again when it shuts.
  @override
  Future<void> loadSources() async {
    sourcesAgain.cancel();
    // Through the daemon's one list of them, which the chips and Settings ›
    // GitHub read too.
    final owner = GitHubHosts.of(widget.daemon);
    await owner.load();
    if (!mounted) return;
    if (owner.error case final e?) {
      setState(() {
        _hosts = const [];
        _error = errorText(e);
      });
      sourcesAgain.failed(e);
      return;
    }
    setState(() => _hosts = owner.hosts);
    _host = _hostNow?.host;
    try {
      _repos = await loadRepos(widget.daemon);
    } on Object {
      _repos = const []; // the filter then has nothing to offer
    }
    await _load();
  }

  /// Asks for the inbox again; [quiet] (the timer) keeps what shows until
  /// it answers, and an error then leaves it as it was. Another inbox than
  /// the one shown shows what the daemon kept of it meanwhile.
  Future<void> _load({bool quiet = false}) async {
    final host = _hostNow;
    if (host == null || host.needsOk || host.needsRestart) {
      // Its token can't be read yet (the notice says why), and an inbox
      // still asked for is another host's.
      asked++;
      if (loading) setState(() => loading = false);
      return;
    }
    final n = ++asked;
    final req = ListGitHubInboxRequest(
      host: host.host,
      repos: _known ? _knownRepos : const [],
      quiet: quiet,
      teams: githubTeamReviews.value,
      updatedDays: githubDays.value,
      wide: _wide.toList()..sort(),
      hide: _hidden,
      owners: _known ? const [] : _owners,
    );
    // Every part of the filter, so another's kept inbox never shows.
    final key = [
      req.host,
      req.repos.join(' '),
      req.teams,
      req.updatedDays,
      req.wide.join(' '),
      req.hide.join(' '),
      req.owners.join(' '),
    ].join('\n');
    if (!quiet) {
      beginLoad(n);
      if (shown != key) unawaited(_showKept(n, key, req));
    }
    try {
      final r = await widget.daemon.client.listGitHubInbox(req);
      if (n != asked || !mounted) return;
      setState(() {
        _show(key, r);
        cachedAt = null;
        okAt = r.atMs == 0
            ? clock()
            : DateTime.fromMillisecondsSinceEpoch(r.atMs.toInt());
        failed = false;
        _error = r.stale.isEmpty ? null : r.stale;
      });
    } on Object catch (e) {
      if (n == asked && mounted && quiet) {
        // The last answer stays, saying it's from then: only when what
        // shows is this filter's (another's time isn't its).
        if (shown == key) setState(keepLastAnswer);
      } else if (n == asked && mounted) {
        setState(() {
          // Another filter's rows aren't what this one asked for.
          if (shown != key) _inbox = shown = null;
          failed = false;
          _error = errorText(e);
        });
      }
    } finally {
      if (n == asked && mounted) setState(() => loading = false);
    }
  }

  /// Shows the inbox the daemon kept from last time, until GitHub answers.
  Future<void> _showKept(int n, String key, ListGitHubInboxRequest req) async {
    try {
      final r = await widget.daemon.client.listGitHubInbox(
        req.deepCopy()..cached = true,
      );
      // GitHub answered first, or nothing was kept.
      if (n != asked || !mounted || !loading || r.atMs == 0) return;
      setState(() {
        _show(key, r);
        cachedAt = DateTime.fromMillisecondsSinceEpoch(r.atMs.toInt());
      });
    } on Object {
      // Nothing kept: GitHub's answer decides.
    }
  }

  void _show(String key, ListGitHubInboxResponse r) {
    shown = key;
    _inbox = r;
    if (_details == null && !_items.any((x) => sameRef(x.ref, _picked))) {
      _picked = _items.firstOrNull?.ref;
    }
  }

  @override
  void open(GitHubItem it) {
    setState(() {
      _picked = it.ref;
      _details = (ref: it.ref, pull: it.pull);
    });
    viewFocus.requestFocus(); // the list, which had it, goes
  }

  /// Back to the inbox, asked again quietly.
  @override
  void back() {
    setState(() => _details = null);
    unawaited(_load(quiet: true));
    showList();
  }

  List<String> get _hidden => githubHidden.value[_hostNow?.host] ?? const [];
  List<String> get _owners => githubOwners.value[_hostNow?.host] ?? const [];

  void _setHidden(List<String> hidden) {
    final host = _hostNow?.host;
    if (host == null) return;
    setState(() => githubHidden.value = {...githubHidden.value, host: hidden});
    unawaited(_load());
  }

  void _setOwners(List<String> owners) {
    final host = _hostNow?.host;
    if (host == null || listEquals(owners, _owners)) return;
    setState(() => githubOwners.value = {...githubOwners.value, host: owners});
    unawaited(_load());
  }

  void _setDays(int days) {
    if (days == githubDays.value) return;
    setState(() {
      githubDays.value = days;
      _wide.clear();
    });
    unawaited(_load());
  }

  /// Review requested of me only, or of my teams too: remembered, and
  /// asked again.
  void _whose(bool teams) {
    if (teams == githubTeamReviews.value) return;
    setState(() => githubTeamReviews.value = teams);
    unawaited(_load());
  }

  /// Starts the daemon again (from the app, in the login session, as
  /// this build), so it can reach the keychain.
  void _restart() => unawaited(
    tryOrShow(context, () async {
      await widget.daemon.restartDaemon();
      if (mounted) await loadSources();
    }),
  );

  /// Whether a pull request's page covers the list.
  bool get _pageOpen => _details?.pull ?? false;

  /// Tells the open pull request's page to ask again (its pane reads it).
  final ValueNotifier<int> _pageRefresh = ValueNotifier(0);

  /// Refresh and ⌘R: the pull request's page when one is open, else the
  /// inbox.
  void _refresh() {
    if (_pageOpen) {
      _pageRefresh.value++;
    } else {
      unawaited(_load());
    }
  }

  // Its hosts are read again when Settings shuts ([_settingsShut]).
  void _settings() =>
      widget.daemon.openSettings(section: SettingsSection.github);

  @override
  Widget build(BuildContext context) {
    noteGitHubView(_host, _picked, _details); // kept across launches
    final hosts = _hosts;
    final host = _hostNow;
    final details = _details;
    return listView(
      refresh: _refresh,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GitHubBar(
            hosts: hosts ?? const [],
            host: host,
            known: _known,
            knownRepos: _knownRepos.length,
            owners: _owners,
            hidden: _hidden,
            seen: reposIn(_inbox),
            onOwners: _setOwners,
            onHidden: _setHidden,
            onDays: _setDays,
            // A pull request's page says its own (one line a screen);
            // this one is the list's behind it.
            loading: !_pageOpen && loading,
            updated: _pageOpen ? null : cachedAt,
            failed: !_pageOpen && failed,
            onHost: (h) {
              setState(() {
                _host = h;
                _inbox = null;
                _details = null;
                _wide.clear();
              });
              unawaited(_load());
            },
            onKnown: (known) {
              if (known == _known) return;
              setState(() => githubKnownRepos.value = known);
              unawaited(_load());
            },
            onRefresh: _refresh,
            onClose: widget.daemon.back,
          ),
          const BarsRow(),
          Expanded(
            child: hosts == null
                ? const SizedBox()
                : host == null
                ? NoHost(onSettings: _settings, error: _error)
                : details != null
                ? BackSwipe(onBack: back, child: _detailsPane(details))
                : _list(host),
          ),
        ],
      ),
    );
  }

  Widget _detailsPane(GitHubPick details) {
    final (:ref, :pull) = details;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        backBar('The inbox'),
        Expanded(
          child: pull
              ? GitHubPullPane(
                  key: ValueKey('${ref.host} ${ref.repo} ${ref.number}'),
                  daemon: widget.daemon,
                  ref: ref,
                  refreshes: _pageRefresh,
                )
              : GitHubIssuePane(
                  key: ValueKey('${ref.host} ${ref.repo} ${ref.number}'),
                  daemon: widget.daemon,
                  ref: ref,
                ),
        ),
      ],
    );
  }

  Widget _list(GitHubHost host) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (host.needsOk || host.needsRestart)
          TokenNotices(
            needsOk: host.needsOk,
            needsRestart: host.needsRestart,
            problem: host.problem,
            // The button shows it busy and its error (ADR 0153).
            onAllow: () async {
              await widget.daemon.client.allowGitHubToken(
                AllowGitHubTokenRequest(host: host.host),
              );
              await loadSources();
            },
            onRestart: _restart,
          )
        else if (host.problem.isNotEmpty)
          Notice(host.problem, action: 'Settings…', onAction: _settings),
        if (_error case final e?)
          Notice(
            _inbox == null
                ? e
                : 'Showing what GitHub said at '
                      '${_time(_inbox!.atMs.toInt())}: $e',
          ),
        Expanded(
          child: Focus(
            focusNode: listFocus,
            autofocus: true,
            onKeyEvent: onListKey,
            child: _inbox == null
                ? loading && slow
                      ? const RowsLoading()
                      : const SizedBox()
                : ListenableBuilder(
                    listenable: Listenable.merge([
                      githubCardOrder,
                      githubCollapsed,
                    ]),
                    builder: (context, _) => InboxCards(
                      daemon: widget.daemon,
                      sections: _sections,
                      picked: _picked,
                      days: githubDays.value,
                      whose: Whose(onPick: _whose),
                      onOpen: (it) {
                        listFocus.requestFocus();
                        open(it);
                      },
                      onOlder: (id) {
                        setState(() => _wide.add(id));
                        unawaited(_load());
                      },
                      onHide: (repo) => _setHidden({..._hidden, repo}.toList()),
                      selectedRow: selectedRow,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  static String _time(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.hour}:${two(d.minute)}';
  }
}
