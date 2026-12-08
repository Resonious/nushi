# Git and worktrees

How git runs, the diffs, dots and blame with no click behind them, stage, commit and push, and related worktrees.

Back to the [security notes](../security.md): the trust model, the other pages and how to add an entry.

### Fetch for a pull request chat

Starting a chat on a pull request runs `git fetch` in the folder. The repository's own transport config is live, so a downloaded folder's `.git/config` can run a command there, before any card.

- **Runs:** `git fetch` in the chat's folder, as the user's own fetch would.
- **Reads:** the repository's transport config, live:

  ```
  core.sshCommand
  remote.<name>.uploadpack
  credential.helper
  url.*.insteadOf
  ```

- **Not covered:** a downloaded folder's `.git/config` can run a command when the chat starts.
- **Not covered:** ADR 0023 accepts what a downloaded folder's `.git/config` brings.
- **Not covered:** the keys are not blanked, because blanking them would break per-repository ssh setups.
- **See:** [ADR 0023](../adr/0023-warn-before-a-folder-runs-code.md), `internal/git/`.

### How git runs

Git runs as you in a client's folder, with the settings below. Filter drivers and hooks still run in some places, listed under Not covered.

- **Runs:** git, as you, in a client's folder, with these settings:

  ```
  core.fsmonitor            off
  --no-ext-diff
  --no-textconv
  core.hooksPath=/dev/null
  signature checks          off
  GIT_NO_LAZY_FETCH=1
  LC_MESSAGES=C
  --ignore-submodules=dirty
  ```

- **Limits:** git's messages are in English, through `LC_MESSAGES=C`, because Nushi reads some of them.
- **Limits:** the panel's status runs without filter drivers.
- **Not covered:** Changes and new worktrees still run filter drivers, for example git-crypt and lfs.
- **Not covered:** stage, commit and push run filters or hooks as you; see their entries below.
- **See:** `internal/git/run.go`, `internal/git/git.go`.

### A file's changed lines

`GetDiff` with `path`, API 121. The Files pane's source preview asks for one file's change against HEAD. Nothing clicks: it asks on its own.

- **Runs:** when the file is shown.
- **Runs:** again each time the shown file changes on disk, a turn ends or the app commits. There is no click behind it.
- **Runs:** Changes' own git over the file's own folder only, passed as `folder`: the raw diff, numstat and untracked listing.
- **Runs:** filters stay on, as in Changes.
- **Runs:** one more `ls-files -z -- :(literal)<path>`.
- **Reads:** that one file's HEAD text and work-tree text, as Changes does.
- **Limits:** 1 MB a side.
- **Limits:** the path must be local to the folder, checked with `filepath.IsLocal`. Otherwise the call fails with InvalidArgument.
- **Limits:** a symlink is skipped as `a link` and never followed. Git's text for a link is its target's path.
- **Limits:** a file git doesn't track, an ignored one included, comes back skipped as `not tracked`.
- **Limits:** so nothing is compared against text git never had.
- **See:** `internal/api/git.go`, `internal/git/changed.go`.

### The Files tree's dots

`GetDiff` with `names`, API 123. The Files pane asks which files differ from its marks' base. Nothing clicks: it asks on its own.

- **Runs:** when the pane opens, and after its listings change, a turn ends or the app commits. There is no click behind it.
- **Runs:** `git diff --raw` against the work tree, with the repository's own filter drivers off (`noFilters`, as the panel's status).
- **Runs:** `ls-files --others --exclude-standard`, which reads no file's content.
- **Reads:** no file text.
- **Sends:** only paths and statuses.
- **See:** `internal/api/git.go`, `internal/git/run.go`.

### Blame

`GetBlame`, API 155. While Blame is on, the app asks who last changed each line of a shown file. The answer is text anyone who made a commit chose.

- **Runs:** only on the Mac. The phone has no Files pane.
- **Runs:** while Blame is on in the file viewer. Once on, it covers every file the Files pane shows.
- **Runs:** Blame stays on across launches until turned off.
- **Runs:** for the file a tab shows, as it shows. Never for a hidden tab, an image or a file that is not text.
- **Runs:** again each time the file changes on disk or the chat commits. There is no click behind each ask.
- **Reads:** that one file, as `GetFile` does.
- **Limits:** the path is checked with `filepath.IsLocal`. Otherwise the call fails with InvalidArgument.
- **Limits:** the file is opened under the folder's `os.Root`, so no `..` or link leads out.
- **Limits:** a link itself is not blamed. It is answered `a link`.
- **Limits:** only a regular file, 1 MiB at most.
- **Limits:** a binary file is refused, as is one over 10,000 lines. These are the change marks' limits.
- **Runs:** these checks first:

  ```
  ls-files -z -- :(literal)<path>
  check-ignore -q                      (only when ls-files lists nothing)
  rev-parse --verify -q HEAD:./<path>
  ```

- **Limits:** an untracked, ignored or never committed file is answered with that reason and no blame.
- **Runs:** then this, with the text it read on stdin, so git blames exactly what was checked:

  ```
  git blame --incremental --no-textconv --no-ignore-revs-file --contents - -- <path>
  ```

- **Limits:** the repository's own filter drivers are off (`noFilters`).
- **Limits:** the `blame.ignoreRevsFile` list is cleared before git reads it. That file is the repository's choice and is never opened.
- **Limits:** the reason: the commits that file lists would be passed over.
- **Limits:** 30 seconds at most.
- **Limits:** the answer is read to 16 MiB at most.
- **Sends:** per run of lines: the commit's id, its author's name, the author's time and its subject's first line.
- **Sends:** never an email address. The file's text isn't sent back.
- **Limits:** names and subjects are plain: no control or format characters.
- **Limits:** 256 bytes and 1 KiB, as `GetGitHubCommits`.
- **Limits:** the app draws names and subjects as plain text, painted or a tooltip's words. Never as Markdown.
- **Limits:** a press on a name asks the folder's commits as Changes' Commits lists them (ListCommits).
- **Limits:** it then opens the commit there. Otherwise it puts the commit's id on the clipboard.
- **See:** `internal/git/blame.go`, `internal/api/git.go`.

### Related worktrees: which paths count

What a subagent names and what git lists are the agent's to write, `.git/worktrees/*/gitdir` included. So a chat checks each path with git before recording it.

- **Limits:** a chat records a path only if `git worktree list` for its repository has it.
- **Limits:** and only if `rev-parse` there gives the chat's `--git-common-dir`, and that path as the top, by real path.
- **Limits:** a path that stops passing is marked removed.
- **Reads:** `.meta.json`, as a regular file, 64 KB at most. It only says whose a listed worktree is.
- **Runs:** a look, automatic or a client's, runs `worktree list`, `rev-parse`, `merge-base` and `rev-list`. No filter, no hook.
- **Limits:** commits are checked to be object ids. That includes the stored base a present worktree is counted from.
- **Reads:** the modification time of each recorded worktree's `.git` file, with lstat. A link isn't followed and nothing is read from it.
- **Limits:** the reason: to tell a worktree made again at a path (issue #118).
- **Writes:** nothing to the repository: no ref, no removal.
- **Limits:** the paths don't join a chat's `Roots`.
- **Limits:** branch names are data and reach no shell.
- **See:** [ADR 0081](../adr/0081-related-worktrees.md), `internal/features/chats/related.go`, `internal/features/chats/related_main.go`.

### Related worktrees: a workflow's subagents

A workflow's subagents count too. The worktrees their `.meta.json` names and the paths of the files they wrote say whose a listed worktree is.

- **Reads:** both as under Claude's workflows. See [files an agent wrote](chats-and-transcripts.md#claudes-workflows-files-an-agent-wrote) and [agents' worktrees](chats-and-transcripts.md#claudes-workflows-agents-worktrees).
- **Writes:** both are kept on the Workflow call's item.
- **Limits:** the same checks apply as for the chat's own worktrees. The record takes the run's id.
- **Runs:** a look resolves their folders for a real-path comparison. Each distinct folder once, through its links, nothing opened.
- **Runs:** no more of git for them.
- **See:** [ADR 0081](../adr/0081-related-worktrees.md), its amendment of 2026-11-26; [ADR 0127](../adr/0127-claudes-workflows-show-in-the-chat.md); `internal/features/chats/related_workflow.go`.

### Related worktrees: whether a written file counts

Whether a file an agent wrote could count is told without git. The walk reads links and one small file, and opens nothing else.

- **Reads:** each distinct folder an agent chose, resolved through its symlinks: a written file's folder, and the chat's own.
- **Limits:** links are read, nothing is opened.
- **Limits:** a folder gone since is resolved through its nearest one still there.
- **Reads:** every folder from the file's up to the first holding a `.git` is `lstat`ed for one.
- **Reads:** only a regular `.git` file is opened, for its `gitdir:` line. No link followed, nothing but that file, 4 KB at most.
- **Limits:** the `gitdir:` line's target is resolved too.
- **Limits:** it counts only when that names a folder in the repository's `worktrees/`.
- **Limits:** that is the common folder as the last look had it. Before any look, it is the chat's folder's own `.git`, read the same way.
- **Limits:** it counts only when the chat's folder is neither that worktree's top nor inside it.
- **Limits:** each folder's answer, yes or no, is kept in memory, 4,096 folders at most.
- **Limits:** answers are kept until the chat's folder, its repository or git's list of worktrees changes. A look asked for again walks nothing.
- **Limits:** a new written file's folder is walked again, unless it was found in a linked worktree.
- **See:** [ADR 0081](../adr/0081-related-worktrees.md), `internal/features/chats/related_gate.go`.

### Related worktrees: stats and diffs

The stats run with no click behind them, so they run with filters off. A related worktree's diff runs filters, so it needs a click.

- **Runs:** `GetRelatedWorktreeStats` runs with no click behind it.
- **Reads:** a present worktree with the repository's filters off, as `git.Status` does.
- **Reads:** a removed worktree from its commits alone.
- **Limits:** only for paths in the chat's record.
- **Runs:** a related worktree's `GetDiff` runs the filters.
- **Limits:** so the app first sends one only on a click there. Never for a turn's end or an event.
- **Limits:** a diff once read shows again when the tab does, kept within a run.
- **Limits:** after a relaunch it is read again once, when that chat's Changes view shows. The click that first read it stands.
- **Limits:** never for a worktree not read before, nor one gone or removed since.
- **Runs:** that read runs the filter drivers the worktree's config has. Those are the chat's folder's.
- **Not covered:** a worktree's own `config.worktree` (`extensions.worktreeConfig`) can add a filter driver.
- **Not covered:** so can a conditional include: `includeIf` on `onbranch:`, `gitdir:` or `worktree:`.
- **Not covered:** whatever writes those can write the shared config too.
- **See:** [ADR 0081](../adr/0081-related-worktrees.md), its amendment of 2026-12-02; `internal/api/git.go`.

### Related worktrees: how the app shows them

A related worktree's branch and files are the agent's text. The app shows them as plain text and never acts on that worktree.

- **Limits:** the app shows such a branch, and the files in such a diff, as plain text. Control and bidi characters are dropped.
- **Limits:** the app never stages, commits or discards there.
- **Sends:** the user's review comments there go into the chat's box, as the chat's own do.
- **Sends:** the worktree's path and branch go on the comments' lead line, in backticks.
- **Limits:** a worktree whose path or branch isn't valid UTF-8 is left out. Git takes any bytes.
- **Limits:** it is not mended. It is logged without its bytes.
- **Limits:** it is dropped from a stored record as the record loads.
- **Limits:** the reason: a proto string can't hold it, and one in an event would end the client's `Events` stream.
- **See:** [ADR 0081](../adr/0081-related-worktrees.md).

### Related worktrees: asking GitHub whether a branch merged

A removed related worktree may have commits git doesn't show merged. Then the daemon asks GitHub whether a pull request with its branch as head was merged.

- **Runs:** once such a worktree is removed.
- **Sends:** to GitHub, with the user's token.
- **Limits:** only on a host Nushi gives a token to, that the chat's folder has as a remote.
- **Sends:** REST `pulls?head=`, with the branch an agent chose sent as a query value, escaped (issue #83).
- **Limits:** asked once a worktree, and its answer kept.
- **Limits:** one still open is asked again after 5 minutes, then twice as long each time, at most an hour.
- **Limits:** at most 8 a look.
- **Limits:** none for 5 minutes after an error.
- **Limits:** nothing logged but the error.
- **Not covered:** an agent decides which branch names of the chat's own repository are asked about.
- **Not covered:** the agent could ask that itself with `gh`.
- **See:** [ADR 0081](../adr/0081-related-worktrees.md), `internal/features/chats/related.go`.

### A worktree the agent entered

A tool call's item can carry the worktree Claude entered (`WorksIn`). It only offers Move chat here, which the user presses.

- **Reads:** the path from Claude's EnterWorktree and ExitWorktree.
- **Reads:** it is Claude Code's own tool result (`_meta.claudeCode.toolResponse`), not the model's text.
- **Limits:** Claude asks the user before entering a path outside `.claude/worktrees/`. See [docs/facts/claude.md](../facts/claude.md).
- **Limits:** kept only for the main agent's call that didn't fail.
- **Limits:** kept only as an absolute path of valid UTF-8. Mended, it would name another folder.
- **Limits:** it isn't checked with git when the item is made. Nothing follows it, runs there or writes there.
- **Runs:** Move chat here takes the path as any folder the user picks.
- **Limits:** `Move`'s own checks apply: an absolute path to a folder.
- **Writes:** the worktree found there is recorded as Move records any.
- **Limits:** one Nushi didn't make stays one Nushi didn't make. Nushi never removes it.
- **See:** [ADR 0150](../adr/0150-a-chat-keeps-one-folder-and-offers-the-move.md), `internal/features/chats/worksin.go`, `internal/features/chats/move.go`.

### Push

`PushBranch` runs on a click on Push, on the Mac. The repository's pre-push hook runs as you, with no trust card. The checks keep it to the one branch the app showed, never forced.

- **Runs:** this, in the login shell's environment with `GIT_TERMINAL_PROMPT=0`:

  ```
  git push --no-follow-tags --no-recurse-submodules [--set-upstream] -- <remote> refs/heads/<branch>:refs/heads/<branch>
  ```

- **Runs:** the repository's pre-push hook, as you, a folder's own included, with no trust card.
- **Runs:** `CommitStaged` and `PushBranch` are the gits Nushi runs with the repository's hooks on.
- **Reads:** no credential. Your credential helper or ssh agent answers the remote.
- **Limits:** it pushes the folder's checked-out branch alone.
- **Limits:** only the one the app showed (`branch`). Refused when another is checked out by then.
- **Reads:** `branch.<name>.pushRemote` and `remote.pushDefault`, alone, with the push refspecs, in one `git config --get-regexp`.
- **Sends:** to the push remote, when one of those names one apart from its upstream's.
- **Sends:** else to its upstream, when that is a branch of the same name on one of the repository's remotes.
- **Sends:** else to the only remote or `origin`, setting the upstream.
- **Limits:** it refuses a detached HEAD.
- **Limits:** it refuses a local upstream, and an upstream of another name.
- **Limits:** it refuses several remotes without `origin`.
- **Limits:** it refuses a remote with push refspecs of its own (`remote.<name>.push`). Its explicit refspec would pass over them.
- **Limits:** it refuses the remote's default branch, unless the request says the user confirmed it (`to_default`). The app asks first.
- **Limits:** the default branch is the remote's `HEAD` as fetched, else `main` or `master`. That is the branch a team usually protects.
- **Limits:** the refspec has no `+` and the call no force flag, so a remote's config can't make it force.
- **Limits:** `push.followTags` and `push.recurseSubmodules` are overridden.
- **Limits:** it is killed with what it started when the request ends, or after 15 minutes.
- **Sends:** what a failing push printed reaches the app plain: its last 4 KiB, with secrets' shapes masked. Never the log.
- **Limits:** a refused push reaches the log in fixed words, never a branch's or a remote's name.
- **See:** [ADR 0079](../adr/0079-stage-and-commit-from-changes.md), `internal/git/push.go`, `internal/api/git.go`.

### Commit

`CommitStaged` runs only from a click in Changes, on the Mac. Pre-commit hooks and signing run as you, with no trust card.

- **Runs:** `git commit -F -`, in the login shell's environment.
- **Runs:** pre-commit hooks, `commit.gpgsign` and `gpg.program`, as you, a folder's own included, with no trust card.
- **Limits:** only `core.fsmonitor` stays off.
- **Limits:** it refuses when the index or HEAD moved since the app read them.
- **Limits:** it refuses when files outside the folder are staged.
- **Limits:** it is killed with what it started after 5 minutes.
- **Reads:** the message is the user's, 64 KiB at most, never logged.
- **Sends:** what a failing commit printed reaches the app plain: its last 4 KiB. Never the log.
- **Limits:** the reason: a hook can quote the message, as commitlint's `input:` does.
- **See:** [ADR 0079](../adr/0079-stage-and-commit-from-changes.md), `internal/git/staging.go`, `internal/api/git.go`.

### A commit message written by the agent

`WriteCommitMessage` runs on a click, on the Mac, for Claude and Codex. It sends the staged diff to the agent's provider, as anything the agent reads.

- **Sends:** the staged diff, with secrets' shapes masked, cut at 64 KiB, between random marks.
- **Sends:** to a throwaway fork of the chat's session, in its read-only mode. So to the agent's provider.
- **Writes:** the fork is in the chat's record from its making until its delete (2026-11-25).
- **Limits:** so a fork a crash left behind is deleted the next time the chat opens.
- **Limits:** a permission ask there is declined.
- **Limits:** the first tool call ends it. One a user's rule allows outright can start.
- **Limits:** the reply is only text in the field.
- **See:** [ADR 0079](../adr/0079-stage-and-commit-from-changes.md), `internal/features/chats/commit_message.go`.

### Stage files

`StageFiles` runs only from a click in Changes, on the Mac. Filters run, as in the user's own `git add`.

- **Runs:** `git add -A` or `git reset -q` on paths given on stdin, literal.
- **Limits:** each path is checked to be inside the folder.
- **Runs:** with the settings of [How git runs](#how-git-runs).
- **Runs:** filters run, as in the user's own `git add`.
- **See:** [ADR 0079](../adr/0079-stage-and-commit-from-changes.md), `internal/git/staging.go`.

### Stage change blocks

`StageHunks` runs only from a click in Changes, on the Mac. It writes one file's index entry alone, never the work tree.

- **Runs:** `git hash-object -w --path` on the text it makes from HEAD's lines and the work tree's.
- **Runs:** then `git update-index --cacheinfo`, with the entry's mode kept.
- **Writes:** one file's index entry alone. Never the work tree.
- **Reads:** the app names the change blocks by line numbers, never a patch. The daemon reads the texts itself.
- **Limits:** it refuses when the texts, or the index entry, aren't what the app showed.
- **Limits:** it refuses again when HEAD or the entry moved just before `update-index`.
- **Not covered:** that narrows, but does not close, the window an agent's commit could fall in.
- **Limits:** a file a filter driver cleans stages whole.
- **Limits:** so does one whose index the blocks don't rebuild to the very blob, for example a staged line ending.
- **Limits:** so a press never drops a staged change.
- **See:** [ADR 0079](../adr/0079-stage-and-commit-from-changes.md), `internal/git/hunks.go`, `internal/git/blocks.go`.

### What Nushi writes and reads in a repository

Nushi writes into a repository only a few fixed places, and reads only regular files.

- **Writes:** only these, never through a link:

  ```
  .worktrees/
  info/exclude
  what Stage and Commit write (see their entries)
  ```

- **Reads:** only regular files, 1 MB at most.
- **Limits:** 64 MiB at most for Claude's settings and `.mcp.json`.
- **Limits:** bases and commits starting with `-` are refused.
- **See:** `internal/git/read.go`, `internal/git/worktree.go`.

### Switching a folder's branch

Nushi switches a folder's branch only when the user picks one.

- **Runs:** `git switch --no-guess`, to a local branch.
- **Limits:** the name is checked by git's rules first.
- **Runs:** its smudge filters run, as for a new worktree.
- **See:** `internal/git/checkout.go`.

### Renaming a worktree's branch

Nushi renames only a worktree's branch that it made.

- **Runs:** `git branch -m --`, so an old name like `-f` stays a name.
- **Limits:** the new name is checked by git's rules first.
- **Limits:** never a name a local branch or a remote has.
- **See:** `internal/git/branches.go`.

### Removing a chat's worktree and branch

Clean-up after a pull request can delete uncommitted work. It forces only when asked, after the app showed what's lost.

- **Limits:** Nushi forces a worktree removal or `branch -D --` only when asked, after the app showed what's lost. The daemon checks again.
- **Runs:** `RemoveChatWorktree` forces (`git worktree remove --force`) only when the request says so.
- **Limits:** the app sends that only after its dialog named the uncommitted files.
- **Limits:** it removes ignored files too. The dialog says so.
- **Limits:** never mid-turn, and never under another chat that isn't archived.
- **Runs:** `DeleteChatBranch` runs `branch -D` only with no worktree holding the branch.
- **Limits:** a branch with commits its base lacks is deleted only when forced, after a merge GitHub reports.
- **Limits:** logged by what, never the names.
- **See:** [ADR 0063](../adr/0063-clean-up-after-a-pull-request.md), `internal/api/cleanup.go`, `internal/features/chats/cleanup.go`.

### A pull request's branch and checks on GitHub

Clean-up can delete, restore or re-run things on GitHub, with the user's token.

- **Sends:** `DeleteGitHubBranch` deletes `refs/heads/<head>` on the pull request's head repository.
- **Limits:** only for a merged or closed pull request.
- **Limits:** only while that ref is at the pull request's head commit.
- **Limits:** never the default branch.
- **Sends:** `RestoreGitHubBranch` makes the branch again at that commit.
- **Sends:** `RerunGitHubChecks` re-runs the failed jobs of the runs a pull request's failed checks belong to.
- **Limits:** all with the user's token.
- **Limits:** logged by what, never the names.
- **See:** [ADR 0063](../adr/0063-clean-up-after-a-pull-request.md), `internal/api/cleanup.go`.

### Moving a chat

Moving a chat writes nothing into Claude's projects folder itself.

- **Writes:** the Go agent's fork writes the new session there. See [Claude's transcripts](running-agents.md#claudes-transcripts).
- **See:** [ADR 0014](../adr/0014-moving-a-chat-forks-it.md), `internal/features/chats/move.go`.
