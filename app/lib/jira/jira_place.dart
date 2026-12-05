import 'package:flutter/foundation.dart' show ValueNotifier;

import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show JiraSearch;
import 'package:nushi/jira/jira_sources.dart';
import 'package:nushi/jira/jira_tasks.dart' show IssueId;
import 'package:nushi/run_state.dart';
import 'package:nushi/settings/settings.dart';

// What the Jira view showed, kept across launches (ADR 0027's amendment of
// 2026-12-02): an update quits the app, and the view opens again on the
// list (every site or the one kept in `lastJiraSite`; Mine, the sprint, a
// saved search or the JQL typed), the row picked and the issue whose page
// showed. The view says what it shows in one line ([noteJiraView]) and
// takes what was kept as it first opens in a run ([keptJiraView]).

/// What the Jira view shows besides its site.
typedef JiraShown = ({
  bool all,
  JiraList list,
  String jql,
  IssueId? picked,
  IssueId? page,
});

/// The longest JQL, key or site kept.
const _longest = 2048;

/// [shown] as [jiraView] keeps it: nothing when it's as the view opens.
Map<String, Object?>? jiraShownJson(JiraShown? shown) {
  if (shown == null) return null;
  final m = <String, Object?>{
    if (shown.all) 'all': true,
    ...switch (shown.list) {
      MyIssues() => const {},
      Sprint() => const {'list': 'sprint'},
      Jql() => const {'list': 'jql'},
      Saved(:final name, :final jql) => {
        'list': 'saved',
        'name': name,
        'search': jql,
      },
    },
    if (shown.jql.isNotEmpty && shown.jql.length <= _longest) 'jql': shown.jql,
    'picked': ?_id(shown.picked),
    'page': ?_id(shown.page),
  };
  return m.isEmpty ? null : m;
}

/// [saved] as `app.json` holds it; null for anything but a map.
JiraShown? readJiraShown(Object? saved) {
  if (saved is! Map) return null;
  String? s(Object? v) =>
      v is String && v.isNotEmpty && v.length <= _longest ? v : null;
  IssueId? id(Object? v) => switch (v) {
    [final String site, final String key]
        when s(site) != null && s(key) != null =>
      (site: site, key: key),
    _ => null,
  };
  return (
    all: saved['all'] == true,
    list: switch (saved['list']) {
      'sprint' => const Sprint(),
      'jql' => const Jql(),
      'saved' => switch ((s(saved['name']), s(saved['search']))) {
        (final name?, final jql?) => Saved(JiraSearch(name: name, jql: jql)),
        _ => const MyIssues(),
      },
      _ => const MyIssues(),
    },
    jql: s(saved['jql']) ?? '',
    picked: id(saved['picked']),
    page: id(saved['page']),
  );
}

List<String>? _id(IssueId? id) =>
    id == null || id.site.length > _longest || id.key.length > _longest
    ? null
    : [id.site, id.key];

/// Whether the view took what was kept in this run: once, as it first
/// opens.
final ValueNotifier<bool> _taken = runValue(false);

/// What the Jira view opens on as it first opens in a run, given what it
/// has ([now]): what was kept from the last launch, unless something was
/// asked of it meanwhile (a chat's link opened it on an issue). A saved
/// search the site no longer has falls back to Mine, a row gone to the
/// list's first, as the view's own checks do; an issue that can't be read
/// shows its page's own error and its way back to the list.
JiraShown? keptJiraView(JiraShown now) {
  if (_taken.value) return null;
  _taken.value = true;
  final kept = jiraView.value;
  if (kept == null || now.picked != null || now.page != null) return null;
  return kept;
}

/// The Jira view shows [shown]: kept for the next launch.
void noteJiraView(JiraShown shown) {
  if (jiraView.value != shown) jiraView.value = shown;
}
