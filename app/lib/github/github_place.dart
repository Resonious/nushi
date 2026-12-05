import 'package:flutter/foundation.dart' show ValueNotifier, immutable;

import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show GitHubRef;
import 'package:nushi/run_state.dart';
import 'package:nushi/settings/settings.dart';

// What the GitHub view showed, kept across launches (ADR 0027's amendment
// of 2026-12-02): an update quits the app, and the view opens again on
// the host, the row picked and the pull request or issue whose page
// showed. The view says what it shows in one line ([noteGitHubView]) and
// takes what was kept as it first opens in a run ([keptGitHubView]).

/// What [githubView] keeps: the host, the row picked, and the item whose
/// page shows ([pull]: a pull request's; [page] null: the list shows).
@immutable
final class GitHubShown {
  const new({this.host, this.picked, this.page, this.pull = false});

  final String? host;
  final GitHubRef? picked;
  final GitHubRef? page;
  final bool pull;

  /// The longest host or repository kept.
  static const longest = 512;

  /// [saved] as `app.json` holds it; null for anything but a map.
  static GitHubShown? read(Object? saved) {
    if (saved is! Map) return null;
    return GitHubShown(
      host: _string(saved['host']),
      picked: _ref(saved['picked']),
      page: _ref(saved['page']),
      pull: saved['pull'] == true,
    );
  }

  Map<String, Object?> get json => {
    'host': ?host,
    if (picked case final r?) 'picked': _json(r),
    if (page case final r?) ...{'page': _json(r), 'pull': pull},
  };

  static String? _string(Object? v) =>
      v is String && v.isNotEmpty && v.length <= longest ? v : null;

  /// A ref saved as `[host, owner/name, number]`.
  static GitHubRef? _ref(Object? saved) => switch (saved) {
    [final String host, final String repo, final int number]
        when _string(host) != null && _string(repo) != null && number > 0 =>
      GitHubRef(host: host, repo: repo, number: number),
    _ => null,
  };

  static List<Object> _json(GitHubRef r) => [r.host, r.repo, r.number];

  static bool _same(GitHubRef? a, GitHubRef? b) =>
      a?.host == b?.host && a?.repo == b?.repo && a?.number == b?.number;

  @override
  bool operator ==(Object other) =>
      other is GitHubShown &&
      other.host == host &&
      _same(other.picked, picked) &&
      _same(other.page, page) &&
      other.pull == pull;

  @override
  int get hashCode => Object.hash(host, picked?.number, page?.number, pull);
}

/// Whether the view took what was kept in this run: once, as it first
/// opens.
final ValueNotifier<bool> _taken = runValue(false);

/// What the GitHub view opens on as it first opens in a run, given what
/// it has ([host], [picked], [page]): what was kept from the last launch,
/// unless something was asked of it meanwhile (a chat's link opened it on
/// an item). A page that can't be read since shows the page's own error
/// and its way back to the list, as one opened by hand would.
({String? host, GitHubRef? picked, ({GitHubRef ref, bool pull})? page})?
keptGitHubView(
  String? host,
  GitHubRef? picked,
  ({GitHubRef ref, bool pull})? page,
) {
  if (_taken.value) return null;
  _taken.value = true;
  final kept = githubView.value;
  if (kept == null || host != null || picked != null || page != null) {
    return null;
  }
  return (
    host: kept.host,
    picked: kept.picked,
    page: switch (kept.page) {
      final r? => (ref: r, pull: kept.pull),
      null => null,
    },
  );
}

/// The GitHub view shows [host]'s list, [picked] picked, and [page]'s
/// page if one: kept for the next launch.
void noteGitHubView(
  String? host,
  GitHubRef? picked,
  ({GitHubRef ref, bool pull})? page,
) {
  final now = GitHubShown(
    host: host,
    picked: picked,
    page: page?.ref,
    pull: page?.pull ?? false,
  );
  if (githubView.value != now) githubView.value = now;
}
