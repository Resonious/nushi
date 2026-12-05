import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show GitHubRef, JiraSearch;
import 'package:nushi/github/github_place.dart';
import 'package:nushi/jira/jira_place.dart';
import 'package:nushi/jira/jira_sources.dart';
import 'package:nushi/run_state.dart';
import 'package:nushi/settings/settings.dart';

// What the GitHub and Jira views showed, kept across launches (ADR 0027's
// amendment of 2026-12-02): read back as written, taken once a run, and
// not over an item a chat's link opened the view on.

final _pull = GitHubRef(host: 'github.com', repo: 'garden/beds', number: 7);

void main() {
  test('the GitHub view’s page reads back as written', () {
    final shown = GitHubShown(
      host: 'github.com',
      picked: _pull,
      page: _pull,
      pull: true,
    );
    expect(GitHubShown.read(shown.json), shown);
    expect(
      GitHubShown.read({'page': 'nonsense', 'host': 3}),
      const GitHubShown(),
    );
  });

  test('the Jira view’s list, row and page read back as written', () {
    final shown = (
      all: false,
      list: Saved(JiraSearch(name: 'Weeds', jql: 'labels = weeds')),
      jql: 'project = GARDEN',
      picked: (site: 'garden.example', key: 'GARDEN-4'),
      page: (site: 'garden.example', key: 'GARDEN-4'),
    );
    expect(readJiraShown(jiraShownJson(shown)), shown);
    expect(
      jiraShownJson((
        all: false,
        list: const MyIssues(),
        jql: '',
        picked: null,
        page: null,
      )),
      isNull,
    );
  });

  test('what was kept is taken once a run, and not over a link’s item', () {
    githubView.value = GitHubShown(host: 'github.com', page: _pull, pull: true);
    expect(keptGitHubView(null, _pull, (ref: _pull, pull: false)), isNull);
    expect(keptGitHubView(null, null, null), isNull, reason: 'once a run');
    forgetRunState();
    expect(keptGitHubView(null, null, null)?.page?.ref.number, 7);

    jiraView.value = (
      all: true,
      list: const Sprint(),
      jql: '',
      picked: null,
      page: (site: 'garden.example', key: 'GARDEN-9'),
    );
    const now = (
      all: false,
      list: MyIssues(),
      jql: '',
      picked: (site: 'garden.example', key: 'GARDEN-1'),
      page: (site: 'garden.example', key: 'GARDEN-1'),
    );
    expect(keptJiraView(now), isNull);
    forgetRunState();
    expect(
      keptJiraView((
        all: false,
        list: const MyIssues(),
        jql: '',
        picked: null,
        page: null,
      ))?.list,
      const Sprint(),
    );
  });
}
