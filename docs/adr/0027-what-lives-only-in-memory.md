# 0027. What lives only in memory

## Context
Nushi keeps little on disk: a JSON file per chat (ADR 0010), each agent's remembered mode and picks, the trusted folders, and the app's settings. The agent keeps the conversation (ADR 0008).

## Decision
- The daemon keeps in memory only: each chat's transcript (rebuilt from the agent with `session/load` after a restart), its queue of messages, its usage and cost, side chats, terminals, and whether the agent can delete its history (learned by starting it once per run).
- The app keeps in memory only: what is written in each chat's box (its draft, side question included), the last context breakdown per chat, and checked MCP states per folder. It keeps on disk, in the data folder, `app.json` (panel, cards, panes, scopes, worktree choices, open terminal panels) and `reviews.json` (review comments, the app's drafts).
- After a daemon restart chats reopen only when opened or prompted (each is an agent process); an archived chat shows no history until unarchived.
- One exception, so a crash leaves no copy of a conversation behind: the ids of sessions forked from a chat that nobody will see again (side chats, a `/context` run whose delete failed) are kept in the chat's file until the agent has deleted them; a fresh agent deletes them the next time the chat opens, or Delete does. Side chats themselves still end with the daemon, and when no app has followed the daemon for two minutes.

## Consequences
- A daemon restart loses queues, usage, running turns and pending prompts, side chats and terminals; quitting the app loses drafts.
- Storing any of these needs a reason and a new place on disk.

## Amendment (2026-10-26)
Each chat's transcript is also copied to disk as it settles, in the data folder, unless turned off ([ADR 0047](0047-nushis-copy-of-transcripts.md)): after a restart a chat shows its copy until the agent has replayed it, and an archived chat shows it too.

## Amendment (2026-10-29)
The app also keeps on disk, in the data folder, `context.json` (each chat's last context breakdown, categories only) and `pulls/` (the pull requests read last), beside `app.json`, `reviews.json` and `drafts.json` (ADR 0062): each written whole, 0600.

## Amendment (2026-10-30)
The app also keeps in memory only what's written in a GitHub or Jira comment box and not posted (a thread's reply, a pull request's or issue's comment, an inline comment being written, a review's text), by what it answers (host, repository, number, and the thread or `comment`, `review`), with each pull request's tab and Files' file and lines as left: a look at a chat comes back to them. Posting, emptying the box or a reply's Cancel clears it; quitting loses it, as ADR 0062 leaves such boxes off disk.

## Amendment (2026-11-01)
GitHub's and Jira's drafts and a review's inline comments moved to disk ([ADR 0073](0073-comment-drafts-kept-on-disk.md)); a pull request's tab and Files' file and lines stay in memory.

**Note (ADR [0115](0115-closing-a-side-chat-archives-it.md)):** a side chat with messages closed with its × is kept as an archived chat, on disk like any.

## Amendment (2026-12-02)
An update quits the app and opens the new one at once, then restarts the daemon once the chats are idle; what lived only in memory read as reset. Moved to disk, in `app.json` through its prefs (bounded, and a chat deleted is pruned from them):
- `where`: the chat picked, the view in its place (a chat, GitHub, Jira), the Settings page open, and the last 50 places visited for Back and Forward with where they're at. At launch, once the chats are listed and nothing was picked meanwhile, they come back: a chat deleted or archived meanwhile falls back to the nearest place in the visits that still is, else nothing is picked. The chat is picked as by hand, so it shows its copy at once and reopens only as a pick would.
- `chatLooks`: each chat as it was left, for the last 50 chats changed and 64 KB at most: its tab, the subagent's, command's or workflow's pane open (put back once the chat loads, if its call is there), whether its side chat's pane is hidden, its browser tabs' addresses (10, each 1,024 characters at most) and the one showing, its terminal panel's tab, the file picked in Changes and the Files tree's open folders (50). Saved as the app goes to the back or quits. Find bars stay in memory: one that reopens by itself is a surprise.
- In `chatLooks` too, where its transcript was read, scrolled up: an anchor, not a pixel offset ([ADR 0154](0154-a-transcripts-place-kept-as-an-anchor.md)).
- `chatFolds`: the tool calls and thoughts opened by hand in each chat's transcript, by item id: the last 200 opened a chat, for the last 20 chats changed, 32 KB at most. Closing one by hand drops it. The ids were kept for every chat at once in memory before; kept by chat now, a chat's call doesn't open another's of the same id.
- `pullTabs`: each pull request's tab, the last 50 changed (ADR 0073's last consequence no longer holds for the tab).
- In the daemon, the chat's record (`sessions/<id>.json`) keeps `Last`: the last turn's usage (context used and size, cost, tokens) and how long it worked, written in the save that ends a turn, never on a usage report alone. After a restart the chat shows them as they were until the agent reports again; the kept cost isn't counted again on the Usage page.
- In `drafts.json` with each chat's draft (ADR 0062's amendment of the same day): the Changes view's commit message, and the side chat's box.
- `filePlaces`: where each file stands in the Files pane, the line at the top (a line number, not a pixel offset) and the cursor's line and column, in the editor and the read-only view alike (the read-only view has no cursor and carries the kept one). Only for a chat's kept or open tabs, 200 at most, for the last 50 chats changed, 64 KB at most; none for a file at its start; a tab closing drops its place. Saved as the app goes to the back or quits. The file opens there from its first frame (the editor's cursor a frame later); one shorter since stops at its end, the cursor on its last line.

Still in memory only after the day's amendments (this one, and the two below on terminals and side chats): find bars and the sidebar's scroll.

## Amendment (2026-12-02, terminals)
A terminal's tab outlives a daemon restart; its shell, output and running command don't. The daemon keeps `terminals.json` in the data folder, written whole and 0600 as tabs open, close, are renamed or moved, and once more as it stops: each tab's chat, id, name (only one given by hand) and folder, in order, 20 tabs a chat and 200 in all (the chats changed last), a name cut at 256 bytes. The folder is where the shell was as the daemon stopped where that reads cheaply without cgo (Linux's `/proc`), else where it opened. Never kept: output, scrollback, what was typed or run, the environment. After a restart each tab is listed as before, with its id, so the app's picked tab (`chatLooks`) still names it and the app needs no change; its new shell starts only when a client first attaches or types to it, in its folder (the chat's if that went), and its output starts with a dim note that the tab was restored and its earlier output wasn't kept. A tab closed, or of a chat archived or deleted, is forgotten; one of a chat gone, archived or without its folder at the restart is dropped.

## Amendment (2026-12-02, side chats)
A side chat open as the update restarted the daemon was gone, and its session was deleted as its chat reopened; after an app relaunch alone it was alive in the daemon but no app could show it again. Now, while a side chat is open, its chat's record keeps what reopening it needs (`Side`, `SidePicks` in `sessions/<id>.json`: its session id, the chat's item it forked after, its mode and picks; never its conversation, which the agent keeps), and its session isn't among the chat's `Throwaway` while kept. One per chat, the first opened.
- The chat's status names it (`ChatStatus.side_chat`, API 161), so an app that comes back shows it again, hidden or shown as the chat's look kept it, with its box from `drafts.json`. Only the Mac's app shows it; the phone has no side chats.
- The daemon stopping keeps it; once the chat reopens after the restart (shown, used within the hour, as chats reopen), the chat's agent loads its session (`session/load`) and its transcript is its own part of the replay; its mode and picks are put back. With no app following for two minutes, its session is closed but it stays kept, and it opens again as its chat is next shown.
- One that can't be loaded (the agent says the session is gone, can't reopen sessions, or the load fails) ends as its × does ([ADR 0115](0115-closing-a-side-chat-archives-it.md)): archived as "Side chat of <title>", the chat saying so once, unless a clean stop saw it empty, which just ends, its session back in `Throwaway`.
- Every other end of its chat's agent (Archive, Delete, Sleep, Reload, a move, the agent quitting) ends it as before: its session goes back to `Throwaway` and is deleted. The code is in one place, `internal/features/chats/side_kept.go`.

## Amendment (2026-12-02, the same screen)
A relaunch is to show the same screen: the same view, what is selected in it and its panes. Where a view was scrolled comes second, kept where that is cheap and safe. What was being read comes back; what was being answered or typed (a dialog, a menu, ⌘K, a find bar, a comment box opened on lines) doesn't, as one that reopens by itself is a surprise. Each kind is kept in its own file, which a view calls in one line as it opens and in one as what it shows changes.
- The Changes view (`changes_place.dart`, in `chatLooks`): besides its file, the commits picked in Commits (none when the newest alone was, as the view picks it anyway), the related worktree shown and its scope, and where the file's diff was read. A commit or a file gone since falls back as the view's own checks do (the newest commit, the scope's first file). A related worktree comes back unread, its button asking for the read, as only a click runs `GetDiff` there ([ADR 0081](0081-related-worktrees.md)).
- A diff's place (`diff_places.dart`): the line of one side at the view's top and where its row began, never a pixel offset, so another width or font still opens at that line. It is put back with `diff_view`'s `jumpToLine` as the diff first lays out, the diff laid out unseen until then (`Waits.handover` at most), so it first shows where it was read.
- `pullFiles` (`pull_tabs_kept.dart`): the file shown under each pull request's Files changed and its diff's place, the last 50 changed; the note of 2026-11-01 on Files' file no longer holds across a relaunch. The lines a comment was being written for stay in memory, a box being answered.
- `githubView` and `jiraView` (`github_place.dart`, `jira_place.dart`): the GitHub view's host, row picked and the pull request or issue whose page showed (its tab and file as above); the Jira view's list (every site or the one kept; Mine, the sprint, a saved search or the JQL typed, 2,048 characters at most), row picked and the issue whose page showed. They are taken as the view first opens in a run, unless a chat's link opened it on an item meanwhile. Showing them asks GitHub or Jira for what opening that page by hand would; a saved search gone falls back to Mine and a row gone to the list's first, as the views' own checks do, and a page that can't be read shows its own error and its way back to the list.
