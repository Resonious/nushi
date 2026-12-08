import 'package:flutter/widgets.dart'
    show TextEditingValue, TextSelection, WidgetsBinding;
import 'package:nushi/chats/chat.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';

/// A chat to start on a Jira issue: its site, key and summary, and a
/// worktree on [branch] if [worktree] (on when the issue is picked).
class IssueChat {
  new({
    required this.site,
    required this.key,
    required this.summary,
    required this.branch,
    this.worktree = true,
    this.github,
  });

  /// A GitHub pull request or issue: its worktree starts on a pull
  /// request's head (the daemon fetches it), an issue's on a branch named
  /// from it.
  new github(GitHubItem it)
    : this(
        site: '',
        key: '${it.ref.repo}#${it.ref.number}',
        summary: it.title,
        branch: it.pull ? '' : issueBranch('${it.ref.number}', it.title),
        github: GitHubLink(
          host: it.ref.host,
          id: it.id,
          repo: it.ref.repo,
          number: it.ref.number,
          pull: it.pull,
        ),
      );

  /// Jira issue [i] of [site], on a branch named from it.
  new jira(String site, JiraIssue i)
    : this(
        site: site,
        key: i.key,
        summary: i.summary,
        branch: issueBranch(i.key, i.summary),
      );

  final String site;
  final String key;
  final String summary;
  String branch;
  bool worktree;

  /// The GitHub item it is, if it isn't a Jira issue.
  final GitHubLink? github;
}

/// Puts the link of Jira issue [issue] (its page on its site) in the box
/// of [chat], just started on it, with nothing sent: the link alone, a
/// line after it for what the user writes, the caret there and the focus
/// too. Only into an empty box, and only from the start, so a reopen, a
/// relaunch or a session opened from the list never puts it in again. A
/// GitHub item puts nothing.
void putIssueLink(ChatState chat, IssueChat issue) {
  if (issue.github != null || issue.site.isEmpty) return;
  final draft = chat.draft;
  if (!draft.isEmpty) return;
  final text =
      'https://${issue.site}/browse/${Uri.encodeComponent(issue.key)}\n';
  draft.text.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
  // After the frame: the chat's box is built by then, and the dialog the
  // start came from has given the focus back.
  WidgetsBinding.instance.addPostFrameCallback((_) => draft.focusBox?.call());
}

/// The branch for a chat on an issue: [prefix] (a Jira key, uppercase so
/// Jira links it, or a GitHub issue's number), then [title]'s ASCII
/// letters and digits, lowercase, words joined by "-", 40 characters of
/// title at most, cut between words; [prefix] alone when it has none. The
/// daemon's model.Slug is the same rule, for the branches it names.
String issueBranch(String prefix, String title) {
  final words = title
      .toLowerCase()
      .split(RegExp('[^a-z0-9]+'))
      .where((w) => w.isNotEmpty);
  var out = '';
  for (final w in words) {
    if (out.length + w.length + 1 > 40 && out.isNotEmpty) break;
    out = out.isEmpty ? w : '$out-$w';
  }
  if (out.length > 40) out = out.substring(0, 40);
  return out.isEmpty ? prefix : '$prefix-$out';
}
