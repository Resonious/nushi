# GitHub and Jira

Where tokens come from and go, how others' text is shown and sent to agents, merging, editing and the keychain.

Text from GitHub and Jira is written by other people. Nushi treats it as data, never as instructions. Tokens are the user's. A GitHub token goes only to its own host. A Jira token goes only to the site or Atlassian's gateway.

Back to the [security notes](../security.md): the trust model, the other pages and how to add an entry.

## Others' text sent to agents

### Reply cards

Fix checks, Address and Send to agent put GitHub's text in reply cards in the chat's box. A quote could try to pass itself off as the user's words.

- **Sends:** the cards only with the user's next message.
- **Sends:** every line of a quote behind `> ` (`withReplies`), so its text can't end the quote.
- **Sends:** the card's own words, saying the quote is data.
- **Limits:** an author outside the repository is marked.
- **See:** [ADR 0045](../adr/0045-github-through-our-own-client-gh-login-first.md), `app/lib/composer/reply_cards.dart`

### The card's lead line

A reply card's lead line names GitHub logins outside the quote, for example "Review comments from @octo". This tells the agent whose words they are.

- **Limits:** a login is named only when it matches a login's shape: letters, digits, dashes, 39 at most, a bot's `[bot]`.
- **Limits:** anything else is shown as "someone".
- **Limits:** the daemon's messages keep logins inside the data.
- **See:** `app/lib/composer/reply_cards.dart`

### What a card asks the agent

The words a card asks the agent are the user's to write, in Settings › GitHub. They are stored as `app.json`'s `cardAsks`.

- **Reads:** `app.json`'s `cardAsks`.
- **Limits:** plain text only.
- **Limits:** 2,000 characters at most.
- **Limits:** no control characters but line breaks and tabs.
- **Limits:** no bidirectional overrides.
- **Limits:** checked as typed and again when read. A value that fails the check is replaced by the default.
- **Limits:** the line saying the quote is GitHub's text, data, not instructions, always follows the asks. No setting removes it.
- **See:** `app/lib/github/github_asks_settings.dart`

## Others' text shown in the app

### GitHub's Markdown

GitHub's text is rendered as GitHub renders it. A bad renderer could let someone's text run as markup the reader didn't see.

- **Limits:** parsed as a browser does.
- **Limits:** written back from what GitHub's sanitizer keeps.
- **Limits:** tested against GitHub's renderer and fuzzed.
- **See:** [ADR 0045](../adr/0045-github-through-our-own-client-gh-login-first.md)

### GitHub's plain-text fields

Every field of GitHub's answer that holds someone's words and isn't Markdown is decoded plain (`githubapi.text`). Hidden characters could show the reader one thing while an agent reads another.

- **Reads:** these fields:

  ```
  titles
  labels
  commits' headlines
  commits' authors' names
  checks' and statuses' names, titles and descriptions
  workflows' names
  apps' names
  annotations' paths, titles and messages
  ```

- **Limits:** no control or format characters, so no bidi mark or tag character hides words from the reader that an agent still reads.
- **See:** `internal/githubapi`

### GitHub's refusals

When GitHub refuses a call, its words reach the app.

- **Limits:** plain and bounded: 1 KiB, no control or format characters.
- **Writes:** only the refusal's status to the log (`api.loggable`).
- **See:** `internal/api/logs.go`

### Links in GitHub, Jira and agent text

A link's text can name one address while it points to another.

- **Sends:** addresses from GitHub leave the daemon only when http(s). `webLink` checks again in the app.
- **Limits:** a Markdown link whose text reads as an address on another host opens only after a dialog names where it goes.
- **Limits:** this applies to GitHub's, Jira's and an agent's text.
- **Limits:** examples that count: `[https://github.com/…](https://evil.example)`, a bare `[github.com](…)`, one in `<>` or backticks.
- **Limits:** a name ending in a file's extension, `README.md`, isn't one.
- **Not covered:** a hover can't show the target, as the Markdown's spans have no hover of their own.
- **See:** `app/lib/markdown/markdown.dart`

## GitHub links and a chat's pull requests

### GitHub links as chips

A pull request's or an issue's address in a message, the user's or an agent's, is asked of GitHub with the user's token. So a transcript decides which repositories are asked about.

- **Reads:** only links on a host Nushi gives a token to: github.com, gh's hosts, one given a token in Settings.
- **Sends:** `GetGitHubItems`, by repository and number: one GraphQL query of at most 50 a host.
- **Sends:** the names as variables, checked against GitHub's characters first.
- **Limits:** nothing goes past the host. Another host's link gets no request.
- **Limits:** a chip never polls. It is asked once when built, again on hover past a minute.
- **Limits:** answers are kept in the daemon's memory: 30 s open, 10 minutes merged, closed or unseen.
- **Limits:** 1,000 answers at most, dropped with the host's token.
- **Limits:** a title is one line of plain text: no control or format characters, 1 KiB.
- **Limits:** a title is shown as text, never as Markdown, and never sent to an agent.
- **Limits:** a login is shown only when it has a login's shape.
- **Limits:** since 2026-11-24 the inbox and a pull request's or an issue's page read titles and authors through the same fragments.
- **Limits:** so there too, a title is one line, and an author is shown only when it has a login's shape.
- **Not covered:** any repository an agent names gets asked about. The agent can already ask about it with `gh`.
- **See:** [ADR 0117](../adr/0117-github-links-as-chips-and-a-chats-pull-requests.md), `internal/features/github/items.go`

### A chat's pull requests

An agent can add a pull request it names to the chat's rows. A completed tool call that ran `gh pr create`, or a `create_pull_request` tool, links it to the chat.

- **Reads:** a completed tool call of the chat that ran `gh pr create`. Its title, input or tool is read in any case and spacing, as for a push.
- **Reads:** a `create_pull_request` tool call.
- **Writes:** the first pull request address on a known host in its output, linked to the chat.
- **Limits:** not linked as a reopen replays the call.
- **Limits:** at most 10 pull requests a chat.
- **Limits:** the user can unlink one. That is remembered, so it isn't linked again.
- **Limits:** linking reads nothing from GitHub on its own.
- **See:** [ADR 0117](../adr/0117-github-links-as-chips-and-a-chats-pull-requests.md)

### Inbox searches

Names go into the inbox's searches: repositories and owners, hidden or picked, and the folders' remotes'. A crafted name could add a search qualifier of its own.

- **Limits:** each name is checked against GitHub's characters first.
- **Limits:** a bad one is refused (`InboxFilter.Check`), so none adds a qualifier of its own.
- **See:** [ADR 0046](../adr/0046-the-github-inbox-and-polling.md), `internal/githubapi/items.go`

## GitHub tokens

### Where a GitHub token comes from

A host's token is gh's, or one the user pasted. A token read for the wrong host could leak to it.

- **Runs:** `gh auth token --hostname <host>`.
- **Runs:** gh found on the login shell's PATH or `GH_PATH`.
- **Runs:** gh in the daemon's environment, so gh picks the environment's token, its config's or the keychain's.
- **Runs:** gh in a process group of its own, 10 s at most.
- **Reads:** the token on gh's stdout, never logged.
- **Reads:** gh's hosts: its `hosts.yml`'s keys, read afresh each listing; `GH_HOST`; github.com when `GH_TOKEN` or `GITHUB_TOKEN` is set.
- **Reads:** a pasted token from the keychain item "Nushi GitHub".
- **Limits:** gh having no token is believed for 30 s.
- **Limits:** no gh installed means no gh token.
- **Limits:** an environment or config token only gh would read, with gh missing or failing, is reported in Settings › GitHub, without gh's words.
- **Limits:** a host must be github.com, gh's, or given a token before any token is read for it. This is because gh gives `GH_ENTERPRISE_TOKEN` for any host.
- **Limits:** a host found unknown, such as a GitLab remote or a link in a transcript, is believed unknown for 30 s.
- **Limits:** meanwhile gh's `hosts.yml` and `github.json` are not read again for it, until a token is added or removed. This rule dates from 2026-11-24.
- **See:** [ADR 0045](../adr/0045-github-through-our-own-client-gh-login-first.md), [ADR 0046](../adr/0046-the-github-inbox-and-polling.md), `internal/githubapi`

### Where a GitHub token goes

The token is sent only to its own host. A redirect or a log link could otherwise carry it elsewhere.

- **Sends:** the token only in the `Authorization` header, to its own host.
- **Sends:** never to a job log's link. That link is fetched only when GitHub's 302 names https.
- **Limits:** no redirect is followed. A job log's 302 only gives the link fetched above.
- **Limits:** any redirect but that 302 is an error naming where it goes, never read as an answer.
- **Not covered:** a `GH_TOKEN` in your shell reaches agents as it would a terminal. Nushi adds none.
- **See:** [ADR 0045](../adr/0045-github-through-our-own-client-gh-login-first.md)

### A refused, added or removed GitHub token

A token can be revoked, replaced or removed while answers to it are still on screen or on the way.

- **Runs:** after GitHub refuses a token (a 401 on any call), the host's next call reads it again.
- **Limits:** that read happens at most every 30 s, so a new `gh auth login` is picked up and a revoked token starts gh no more often.
- **Runs:** listing the hosts (Settings › GitHub, the GitHub view) reads the token again at once.
- **Writes:** a token added, removed or refused drops what the last one was shown, on disk and in memory: its inboxes, its items' states.
- **Limits:** an answer to the old token that comes back after is dropped too. Another token may be another account's.
- **See:** [ADR 0046](../adr/0046-the-github-inbox-and-polling.md)

### Removing a pasted GitHub token

Removing a token can fail in the keychain. The user must know when a token is left behind.

- **Writes:** forgets the host first, then deletes the token from the keychain as best it can.
- **Limits:** a token the keychain won't delete stays there, logged without the token, and is never read again.
- **Sends:** the removal answers with the item's name (`token_kept`).
- **Limits:** Settings › GitHub then tells the user it's still in the keychain and to delete it there.
- **See:** [ADR 0045](../adr/0045-github-through-our-own-client-gh-login-first.md), `internal/keychain`

## Writes to GitHub

### Merging a pull request

`MergeGitHubPull`, `EnableGitHubAutoMerge`, `DisableGitHubAutoMerge`, `EnqueueGitHubPull` and `DequeueGitHubPull` write to GitHub with the user's token. They must merge only what the user confirmed, as the user saw it.

- **Sends:** a write only when a client asks. The app asks only from the user's confirmation.
- **Limits:** nothing in Nushi merges by itself.
- **Reads:** before each write, the daemon reads the pull request again.
- **Limits:** it refuses without sending when the pull request is not open.
- **Limits:** it refuses when the user has no write access.
- **Limits:** it refuses when the head is other than the one the client names, a commit's id.
- **Sends:** that head id always, as `expectedHeadOid`.
- **Limits:** it refuses when the base branch is other than the one the client names, as for a pull request retargeted since.
- **Limits:** it refuses a method the repository or its rules don't allow.
- **Limits:** a merge or an enqueue also needs nothing in `MergeBlocks`, so an admin's token isn't carried past a rule. GitHub would take it, unasked.
- **Limits:** auto-merge isn't taken for a draft, a conflict or what could merge now. That goes the direct way.
- **Limits:** there's no bypass in the API, and `jump` is never sent.
- **Limits:** the commit's title is the user's, 1 KiB at most, never logged.
- **Limits:** the commit's message is the user's, 64 KiB at most, never logged.
- **Limits:** GitHub's default title and message come plain and bounded the same way, and are shown as text.
- **Limits:** logins shown, such as who turned auto-merge on or who queued it, are only what has a login's shape, else "someone".
- **Writes:** to the log only the host and what was done (`merge squash`). Never a title, branch, login or GitHub's words.
- **Not covered:** a race with GitHub between that read and the write, for rules only. The head stays checked by GitHub.
- **Not covered:** any client of the API can make these calls, a paired phone too, as for a review.
- **Not covered:** an agent gets no tool for them. But it runs as you, so it could use `gh` or the client token ([ADR 0024](../adr/0024-the-agent-can-read-the-token.md)).
- **See:** [ADR 0069](../adr/0069-merging-a-pull-request.md), `internal/features/github/merge.go`

### Editing a pull request

`EditGitHubPull` writes a pull request's title or description to GitHub with the user's token (API 128). It must not overwrite another person's change unseen.

- **Sends:** `updatePullRequest`, with only the field being changed.
- **Sends:** only when the user saves an edit. Nothing in Nushi edits a pull request by itself.
- **Reads:** before the write, the daemon reads the pull request again.
- **Limits:** it refuses without sending when GitHub doesn't let the user edit it (`viewerCanUpdate`: PermissionDenied).
- **Limits:** it refuses when the field no longer says what the edit began from (FailedPrecondition, reason `changed_since`).
- **Reads:** for the editor, a pull request read since API 128 also carries its description's source as written (`body_source`).
- **Limits:** `body_source` is only valid UTF-8 and `\n` line endings made of it, HTML comments and all.
- **Limits:** `body_source` is shown only as a text field's plain text. It is never rendered or sent to an agent. The sanitized `body` is the one for that.
- **Writes:** `body_source` is kept in `pulls/` as the rest is.
- **Writes:** to the log only the host and what was done (`edit title`, `edit description`). Never the text or GitHub's words.
- **Not covered:** a change in the second between that read and the write can still be overwritten, as on GitHub's page.
- **Not covered:** any client of the API can make the call, a paired phone too, as for a review.
- **Not covered:** an agent gets no tool for it. But it runs as you, so it could use `gh`.
- **See:** `internal/features/github/edit.go`

### Viewed marks and reactions

A file's Viewed mark (`SetGitHubViewed`) and a reaction (`ReactGitHub`) are written to GitHub. They must not be sent without the user meaning to.

- **Sends:** only on the user's click, on that pull request, path or comment.
- **Limits:** a reaction is one of GitHub's eight, checked in the daemon.
- **Limits:** opening or reading marks nothing.
- **See:** [ADR 0045](../adr/0045-github-through-our-own-client-gh-login-first.md)

### Joining a pending review

A review can join one already pending on GitHub. Sending it twice could post comments twice.

- **Reads:** that pending review first.
- **Sends:** only the inline comments it doesn't hold yet, so sending again after a failure never posts one twice.
- **See:** [ADR 0045](../adr/0045-github-through-our-own-client-gh-login-first.md)

## GitHub data on disk

### The GitHub inbox cache

The inbox GitHub gave last is kept on disk.

- **Writes:** `cache/github/<host>.json` (0600).
- **Limits:** dropped when the host's token is added, removed or refused.
- **See:** [ADR 0046](../adr/0046-the-github-inbox-and-polling.md)

### Pull requests kept

Each pull request a chat's tab or widget read last is kept in clear on disk. Anything running as you can read it, as `cache/github/` is.

- **Writes:** `pulls/` in the app's data folder, files 0600 in a 0700 folder.
- **Writes:** its text, comments, threads and checks' summaries.
- **Writes:** since API 127, also its labels, assignees, every review, and each thread's diff hunk.
- **Reads:** since API 127, `GetGitHubCommits` gives its newest 100 commits' first lines and git author names.
- **Limits:** those commits are not kept in `pulls/`. The kept pull request holds only their count.
- **Limits:** the 50 newest pull requests are kept.
- **Limits:** never logged.
- **Limits:** a file is named from the host, repository and number only when those are only GitHub's characters.
- **Limits:** a diff hunk is the code as GitHub quotes it: its last 20 lines, each 400 bytes at most.
- **Limits:** a hunk is code, as `GetGitHubFiles` gives it.
- **Limits:** commits' first lines and git author names are text anyone who pushed a commit chose.
- **Limits:** commits' first lines come plain: no control or format characters, 1 KiB.
- **Limits:** git author names and label names come plain: no control or format characters, 256 bytes.
- **Limits:** a label's color only as six hex digits.
- **Limits:** the app shows these as text, never as Markdown.
- **See:** `internal/githubapi/pull.go`, `internal/githubapi/commits.go`, `internal/githubapi/hunk.go`

## Jira

### Where the Jira token is kept and goes

The Jira token is in the login keychain as "Nushi Jira". It is sent only over HTTPS, so none can send it in clear.

- **Reads:** the keychain item "Nushi Jira". The build that stored it can read it, and a later one after your OK.
- **Limits:** `security find-generic-password -w` gets the OK prompt too.
- **Not covered:** any program of yours can delete it.
- **Sends:** over HTTPS through the system proxy as Basic auth, to the site or Atlassian's gateway.
- **Limits:** a redirect is followed only to https.
- **Limits:** Go drops the header itself when the host changes.
- **See:** [ADR 0042](../adr/0042-jira-cloud-through-our-own-client-tokens-in-the-keychain.md), `internal/jiracloud`

### A Jira issue's text

An issue's text is written by other people and shown in the app.

- **Limits:** rendered as escaped Markdown, fuzzed.
- **Limits:** people's names as plain text, control and bidi characters dropped.
- **Limits:** no avatar image fetched.
- **Limits:** links only http, https or mailto in the daemon's Markdown (`internal/adf`).
- **Limits:** the app opens only http and https links, in the default browser (`webLink`). A mailto link does nothing.
- **Limits:** images only from the issue's attachments, through the daemon.
- **See:** [ADR 0042](../adr/0042-jira-cloud-through-our-own-client-tokens-in-the-keychain.md), `internal/adf`, `app/lib/jira/jira_issue.dart`

### A chat's Jira tools key

A chat's tools key grants that issue's four tools while the daemon runs. On a command line, `ps` would show it.

- **Writes:** the key in the chat's MCP server's environment.
- **Writes:** for Claude, the key in the 0600 MCP config file its Go agent hands claude, removed once claude has started.
- **Limits:** with claude-acp-go v0.4.0 and later, the key is not on claude's command line, so not in `ps`.
- **Not covered:** the agent's writes are its harness's to allow.
- **See:** [ADR 0043](../adr/0043-an-mcp-server-of-nushis-own-for-a-chats-tools.md)

### The Jira cache

What lists and issues showed last, issue text included, is kept on disk. Anything running as you can read it.

- **Writes:** `cache/jira/<site>.json` in the data folder, 0600, its folder 0700.
- **Limits:** never logged.
- **Limits:** dropped with the site, or when its token is replaced.
- **Limits:** an answer to the old token that comes back after is dropped too. The same host may be another account.
- **See:** [ADR 0042](../adr/0042-jira-cloud-through-our-own-client-tokens-in-the-keychain.md)

### Removing a Jira site

Removing a site can fail to delete its token. The user must know when a token is left behind.

- **Writes:** forgets the site first, then deletes its token from the keychain as best it can.
- **Limits:** a token the keychain won't delete (no keyring, a dismissed prompt) stays there, logged without its account, and is never read again.
- **Sends:** the removal answers with the item's name (`token_kept`).
- **Limits:** Settings › Jira tells the user it's still in the keychain and to delete it there.
- **See:** [ADR 0042](../adr/0042-jira-cloud-through-our-own-client-tokens-in-the-keychain.md)

## The keychain

### The keychain on the Mac

Jira's token is in the login keychain as "Nushi Jira". A pasted GitHub token is in the keychain as "Nushi GitHub". A prompt shown by the wrong program could grant access to it.

- **Writes:** keychain failures to the log, with the call, its OSStatus and macOS's words.
- **Limits:** the log never has the account or the secret.
- **Limits:** a daemon that can't be asked never prompts. An OK given then would be recorded for another program.
- **See:** [ADR 0042](../adr/0042-jira-cloud-through-our-own-client-tokens-in-the-keychain.md), [ADR 0045](../adr/0045-github-through-our-own-client-gh-login-first.md), `internal/keychain`

### The keychain on Linux

Jira's and GitHub's tokens go to the freedesktop Secret Service, such as gnome-keyring or KeePassXC. It has no per-program access list, so any program of yours can read an unlocked item.

- **Sends:** tokens over the user's D-Bus session bus: `DBUS_SESSION_BUS_ADDRESS`, else `$XDG_RUNTIME_DIR/bus`.
- **Limits:** Nushi never starts a bus.
- **Writes:** items of the default collection, labelled as on the Mac.
- **Reads:** items found by the attributes `service` and `account`.
- **Limits:** a copy in another collection, left when the default moved, is never read over the default collection's.
- **Writes:** saving a token removes such a copy when its collection is unlocked, without a prompt.
- **Writes:** removing a token removes every copy.
- **Sends:** the session is `plain`. The token crosses the session bus's socket unencrypted, to the keyring only, which any process of yours can reach anyway.
- **Limits:** in a locked collection:
  - Reading without Allow is refused ("needs your OK").
  - Allow, saving a token and removing one show the keyring's own password prompt, dismissed after 5 minutes.
  - A save whose prompt is dismissed fails with "your keyring is locked".
  - A removal whose prompt is dismissed still removes the site or host.
  - It leaves the token in the keyring, logged, and Settings says so, naming the item to delete.
- **Limits:** no Secret Service, or no bus, is an error naming gnome-keyring and KeePassXC. Never a file in its place.
- **Writes:** failures to the log with the method and D-Bus's words, never the account or the token.
- **Not covered:** any program of yours can read an unlocked item, for example:

  ```
  secret-tool lookup service "Nushi Jira" account …
  ```

- **See:** [ADR 0101](../adr/0101-the-daemon-runs-on-linux.md), `internal/keychain`
