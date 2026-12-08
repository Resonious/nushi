# 0117. GitHub links are chips with a hover card; a chat has several pull requests, each a row of the PR widget

Status: accepted, 2026-11-14. Amends [0059](0059-a-chats-pull-request.md) (one pull request a chat) and [0092](0092-the-details-panel-is-claude-codes-rail.md) (the PR widget). Amended 2026-11-16: how they join (below). Amended by [0140](0140-what-a-chats-pull-requests-ask-of-github.md): fetching.

## Context
Three things in Claude's desktop app were liked: a pull request or issue link in a message is an inline chip (its icon, `owner/repo#N · title`) with a hover card (state, author, age, size); its rail lists a session's pull requests, one row each (icon in the state's color, title, `#N +adds −dels`, a CI badge `● 1/2` with a popover, a ⋯ menu); and a session has several. In Nushi such a link is underlined text, a chat has one pull request (`ChatRecord.Pull`: found by its branch's head or linked by hand), and the PR widget is a tall summary of it (checks bar, reviewers, threads with Address, the Merge control, comments). An agent that opens two pull requests, or a stack, leaves all but one outside the chat. Claude's Auto-fix is out of scope (the roadmap's "Fixing CI from the chat").

## Decision
**1. Chips in the transcript.**
- **Which links**: in a message, the user's or the agent's, once it has finished streaming (as file links), an address `https://<host>/<owner>/<repo>/pull/<n>` or `/issues/<n>` (a sub-path or fragment after it allowed) on a host Nushi gives a token to (github.com always; ADR 0045), whose text is the address itself or names the same item (`#n`, `owner/repo#n`, after "PR", "pull request" or "issue" or not). A link with words of its own stays words, with the same hover card. Code, code blocks and tool output are left alone; another host's link stays a plain link and nothing is asked about it.
- **The chip**: one line: the state's icon in its color, `owner/repo#n` in the code font (from the address, so a title can't pose as another item), ` · ` and the title, cut past 420. Fill `raised` (`userBandCodeBlock` in the user's bubble), the hover tint under the pointer, corners `tag`. Without data, the icon muted and `owner/repo#n` alone. A click opens the address as any link does; right-click: Open on GitHub, Copy link, Show in GitHub view, and Link to this chat for a pull request the chat hasn't.
- **The hover card**, after 400 ms, held while the pointer is on it: a `floatBox`, 320 wide: the state pill (Open, Draft, Merged, Closed; an issue closed as completed violet, as not planned grey), `owner/repo #n`, its age; the title, two lines at most; the author's avatar (initials, as Nushi draws people) and login; `+adds −dels` and files, or an issue's comments. No buttons. With nothing to show it says why: GitHub doesn't show it to the account (private or missing: GitHub doesn't say which), sign in (Settings › GitHub), or couldn't ask (with the last known and its age).
- **Icons**: drawn in `line_icons.dart` after GitHub's shapes (pull request open, draft, merged, closed; issue open, completed, not planned), for chips, rows, the header's chip and `StatePill`.

**2. The PR widget becomes rows.** "Pull request", "Pull requests" with two or more; its ⋯: Link pull request…. A row is 44 tall:
- the state's icon, the title (ellipsis), then the CI badge: a dot (red with any failing, amber with any running, else green) and `passed/total`; none when merged, closed or without checks. The row's ⋯ shows under the pointer or focus.
- Under it `#n`, `+adds −dels` and at most one cue, the first that applies: `Merged into main · Clean up…` (when ADR 0063 offers it), `Closed without merging`, `changes requested`, `N threads`, `N new comments`, `Ready to merge`.
- A click opens the Pull request tab on it. The badge's click opens a popover: In progress, Passed, Failed, with Fix checks, Show checks and Open on GitHub.
- Its ⋯: Open on GitHub, Copy link, View changes (the tab's Files), Merge… (ADR 0069's dialog, off with why while blocked), Send open threads to agent (Address), Ready for review on GitHub, Clean up…, Unlink.
- **Leaves the widget**, kept by the tab: the checks bar, the reviewer rows, the threads row, the Merge control, the comments row, the merged and closed notes. Folded: one pull request as today (`pullSummary`); several as "3 open, 1 merged" and the worst checks.
- **Order**: as linked, except that a stack (one's base is another's head, one repository) lists base first.

**3. Several pull requests a chat.**
- **How they join**: found by the branch's head, as now (it follows the branch); **opened in the chat**: when a tool call that ran `gh pr create` or a `create_pull_request` tool completes, the daemon links the first pull request address on a known host in its output, and it stays when the branch changes, so a stack built branch by branch stays whole; **by hand**: Link pull request… (Link another pull request… once there's one; it adds, and its list leaves out those linked), or a chip's Link to this chat. A link merely mentioned is never linked. At most 10.
- **The primary** (`Chat.pull`, all an older client sees, and where the tab first opens): the one the chat started from, else the first open one, else the first.
- **Unlink** is a row's ⋯, remembered by node id, so it isn't found or opened again. Clean up… on a row deletes that pull request's branch on GitHub; the worktree, local branch and archive parts come only once every pull request on the chat's branch has merged or closed.
- **The header's chip** is the chat's pull requests, found ones too (the roadmap's "A found pull request's chip"): the primary's icon, `#n` and badges as today, then `+2`; its hover is the card for one, the rows (no ⋯) for several; a click opens the tab. A narrow header drops the badges first. An issue the chat started from keeps its own chip.
- **The Pull request tab** shows one; with several its head starts with a menu field of the rows, its pick remembered per chat. The sidebar's dot is the worst checks of the open ones.
- **The phone**: the chat bar's chip is the primary's summary and `+2`; a tap opens a sheet of the rows, each opening GitHub. Chips are the Mac's; a tap opens the card as a sheet with Open on GitHub. No linking there.

**Data** (additive, ADR 0004; API 118 or the next free):
- `ChatRecord.Pulls []ChatGitHub` (`Branch` when found by head, `Opened` when the chat's tool opened it) and `NoPulls []string`. `Pull` was still written, as the primary, so the latest release read the file (ADR 0108); a record without `Pulls` takes `Pull` as its first. Amended 2026-11-20: every release reads `Pulls` now, so `Pull` and `NoPull` are no longer written, only read from older records (a write clears `Pull`; relinking clears `NoPull`).
- `Chat.pulls = 22` (all, the primary too); `LinkChatPullRequest.add = 3` (beside the others; without it the link takes the primary's place, as before) and `unlink = 4` (that one; with neither `pull` nor `unlink` the primary goes, as before); `FindChatPullResponse.pulls = 7`.
- `GitHubItem` gains `additions`, `deletions`, `changed_files`, `created_ms`, `check_counts` (passed, failed, running, skipped; skipped count in neither side of `passed/total`, neutral as passed), `merge_state`, `state_reason`, `base`, `head`; the inbox leaves them unset. (Amended 2026-11-24: every read of a pull request or an issue spreads the rows' fragments, so `GetGitHubPull`'s and `GetGitHubIssue`'s items carry these too, `GetGitHubPull` counting its own listed checks. The inbox's items gain only `created_ms` and `state_reason`: its rows show no size, branch, merge state or counts, and GitHub works a merge state out for each pull request asked, so its up to 150 rows still leave those unset.)
- **`GetGitHubItems(refs, quiet) → items, unseen, error`**: up to 50 `owner/repo#n` of one host in one GraphQL query, an alias a repository and an item (`repository { issueOrPullRequest(number) }`), about a point; a `NOT_FOUND` alias is `unseen`, the rest still answer. Rows and chips both use it; `GetGitHubPull` is asked only for the tab's pull request and for Fix checks and Merge…. (Amended 2026-11-24: an older daemon got the rows from `GetGitHubPull` of the primary; one before API 118 is now below the app's floor, [0004](0004-connect-over-unix-socket.md).)

**Fetching and limits.**
- The daemon keeps an item by its ref: 30 s while open, 10 minutes merged or closed, `unseen` 10 minutes, 1,000 at most; it feeds the states' cache.
- The app keeps a store a daemon, for the session, not on disk: a chip asks once when first built (quiet: held back while the bucket is under 200), gathered over 250 ms into one call a host; a hover asks again, not quiet, for what's over a minute old. Chips never poll. A chat's rows ask each minute while it's open and at ADR 0059's moments (a push, a turn's end, the window to the front): about a point a minute for three, less than today's whole pull request (about 2).
- **Enterprise**: a host gh is signed in to, or with a token, works as github.com; one that refuses a field (an old server) is asked again without the check counts, remembered for the host. A host Nushi doesn't know gets no chip and no request.
- **Others' text**: a title is one line of plain text (`githubapi.plain`), never Markdown, never sent to an agent. A chip asks GitHub, with the user's token, about any repository an agent names; the agent can already do that with `gh`, and nothing goes past the host. `docs/security/github-and-jira.md` gets an entry.

## Consequences
- The rows are a glance, not a work surface: merging, reviewers and threads are a click further, in the tab or the ⋯.
- A second pull request the agent opens is no longer lost, and a found one finally has a header chip.
- A transcript full of links costs about a point per 50 links a session.
- Each reader of `Pull` (Clean up, the sidebar's dots, the phone) moves to the list; until then it sees the primary.

## Alternatives considered
- **Rows inside the Changes widget**, as Claude's rail: a card fewer, but local changes and GitHub's fold, hide and reorder separately, and Changes outside git would hold pull requests it can't have.
- **The tall widget once per pull request**: three fill the panel.
- **Linking every pull request a chat mentions**: an upstream fix isn't the chat's work.
- **Chips from the address alone**: no title, most of the point.
- **GitHub's avatar images**: another host to reach and a cache to keep.

**4. A card where the chat opened or merged one.** Live only, as in Claude's app: when a tool call of the open chat opens a pull request (`gh pr create`, a `create_pull_request` tool; the daemon links it, section 3, `Opened`) or merges one linked to the chat (`gh pr merge`, a `merge_pull_request` tool), the transcript shows a card for it after that tool call's turn group, so a collapsed group doesn't hide it. It lives in the app's memory for that open chat only: switching to another chat or restarting the app drops it, and it is never saved with the chat; the chip in the text and the rows stay. It should stand out, as opening or merging a pull request is a big moment in a chat:
- a filled `raised` card, corners `card`, full width of the messages column, with no coloured edge;
- a top line: the state pill (as the hover card; the current state, Open or Merged), `owner/repo #n · author · age` muted;
- the title, two lines at most, in the body's size and weight;
- on the right of the title, the files count and `+adds −dels` as two `tag` chips;
- under a hairline, one line: the CI badge and its words (`2 of 3 checks passed`, `Checks running`, `1 check failing`), or the cue from the row (section 2), or nothing;
- a click opens the Pull request tab on it; the right-click menu is the row's ⋯; no buttons on the card itself.
It reads the same `GetGitHubItems` data as the chips and rows; before it answers, the card shows `owner/repo #n` and the tool output's address. Not on the phone.

## Settled
1. Rows in their own widget, not inside Changes.
2. A chip's click opens the browser, as any link.
3. Only addresses become chips; bare `owner/repo#n` and `#n` stay text.
4. Merge only from the row's ⋯ and the tab.
5. No "Mentioned" list.
6. 10 a chat.
7. GitHub's shapes wherever `StatePill` and the state icons are drawn.
8. The card of section 4: yes, live only, as Claude's app (decided 2026-11-14).

## Amendment (2026-11-16): found only when the chat's own
"How they join" is narrowed for one way in, the words quoted in [0059's amendment](0059-a-chats-pull-request.md): "When opening a new chat it shouldn't include any PRs", and "Let's make sure the PR link is attached to that specific chat better." **Found by the branch's head** now means: a branch a tool call of the chat pushed, a pull request opened in the chat's life (from its start, a fork's from its parent's, until it was archived), and of two chats that pushed the branch, the one that pushed last before it was opened; an archived chat finds nothing new. Found links saved before that were opened outside the chat's life are dropped as the rows are asked (`GetGitHubItemsRequest.chat_id`), not remembered as unlinked. Opened in the chat and by hand are unchanged; Link pull request… offers the branch's pull request first. Data: `ChatRecord.Pushed`, `Since`, `ArchivedAt` (new keys, so the latest release reads the file, ADR 0108); `FindChatPullRequest.suggest = 3`, `FindChatPullResponse.branch_pull = 8`, `GetGitHubItemsRequest.chat_id = 3` (API 119).

## Amendment (2026-11-24): a cancelled check failed
What a check's state counts as is one table, `githubapi.KindOf` (and `checkKind` in the app, the same states with the same answers): a neutral check passed, a cancelled one failed, as GitHub's rollup and its merge gate have it; skipped and stale neither; anything else running. The row's counts, the merge blocks, `GitHubCheck.failed`, the checks list and the lights all read it, so a cancelled check is drawn and counted as failed everywhere (in the app every reader, the Checks tab's label, Fix checks, a line's words, Send to agent and Re-run among them, asks `checkKind`, never `GitHubCheck.failed`, so an older daemon's answer reads alike) (the list and the merge blocks counted it as neither before), and a neutral one is listed with the passed. A run cancelled because a newer run of the same check (its app, workflow and name) replaced it, as a concurrency group's cancel-in-progress does, is left out of the head's checks (2026-11-24): GitHub's merge gate judges only the newest, so it neither blocks a merge nor shows as failing.

## Amendment (2026-11-25): a cancelled check is its own kind
Reported: a cancelled check showed with the red failed mark and "1 failing", where GitHub draws it with its own grey mark and names it cancelled. `KindOf` and `checkKind` now answer cancelled for it (timed out, startup failure and action required stay failed). What asks whether a pull request may merge keeps the 2026-11-24 answer: the merge blocks, `GitHubCheckCounts.failed` (with `cancelled` beside it, API 148) and `GitHubCheck.failed` still count it as not passed. What shows or names it doesn't: a grey stop sign, "Cancelled after 30m", its own count ("2 failing, 1 cancelled"), a grey share of the bar and a grey light, red only when something failed; Fix checks and Send to agent leave it out, and Re-run takes it. A commit failing only on cancelled checks is told apart too (`GitHubCommit.cancelled`, API 149).

## Amendment (2026-11-26): no dot between a line's parts
A middle dot between parts reads as an AI tell (issue 119). The chip's address and title are apart by a gap, not ` · `; the live card's top line is `owner/repo #n, author, age`; a row's cue follows its counts after a comma (`+48 −12, changes requested`, `#12, 2 threads`), since a count beside a count reads as one number. Clean up… is a pill button at the end of the title's line, in the place an open row's checks badge has: a control with a face beside a cut title, where bare link text after the title's ellipsis read as a run-on sentence. On the line under it the state keeps its place at the end and gives way last: the counts are cut first, and the state is cut only when it alone is wider than the line (`#215 +88 −20, merged into main`). A cue after the counts' comma is lower case; the live card's foot, where it stands alone, starts it with a capital.

## Amendment (2026-12-06): no pull requests on the phone
The phone is for sending prompts and reading what comes back, not the Mac's views again. Its chat bar has no pull request chip and no sheet of the rows, and it asks the daemon for no chat's pull requests. A message's link chips stay, as the Mac draws them; a tap opens the address in the browser as any link does, in place of the card as a sheet.
