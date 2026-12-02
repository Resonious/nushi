# 0035. Sessions started elsewhere open as chats, not copies

## Context
An agent's sessions outlive Nushi's chats: started with `claude` or `codex` in a terminal, or by another app. Nushi keeps no transcript of its own (ADR 0008, 0027), and every agent but ACP lists its sessions (`session/list`) and reopens one (`session/load`). A session may still be open where it started.

## Decision
- The New chat dialog's second step lists the picked agent's sessions in the folder (from No folder, every folder's) that aren't Nushi's: not a chat's, nor one a chat had before a move or rewind, nor a throwaway fork; and not a fork at all (each agent's own mark: Claude's `forkedFrom`, Codex's `forked_from_id`, omp's `parentSession`), nor a subagent's (the agents leave those out themselves). Opening one makes it a chat in that folder through `session/load`, as after a daemon restart; nothing is copied, and Delete then deletes (or archives) its history as for any chat.
- Listing follows capabilities: an agent without `session/list` and `session/load` has no list.
- Two writers: warn, don't block. Where it's cheap and reliable, Nushi tells a session open elsewhere, and only looks: Claude's running CLIs' records (`~/.claude/sessions/<pid>.json`, the process alive and started when the record says), Codex's thread writer lock and omp's session owner lock (F_GETLK, never taken), Ante's `events.jsonl` held open (lsof; Ante takes no lock). Claude and Ante let both write: opening asks first, saying neither will see the other's turns. Codex and omp let one process write (Codex refuses the second, omp moves it to a new session), so such a session isn't offered until it's closed there.

## Consequences
- A session opened from a terminal is a chat like any other: sleep, archive, rewind, move, open in a terminal, delete.
- The checks for open sessions and forks read the agents' private files; a new agent version can change them (each lives in the agent's own package).
- A user's own fork (`claude --fork-session`, `codex fork`) isn't listed either.
- Deleting an omp chat leaves omp's history, so its session can be opened again.

## Alternatives considered
- Copying the transcript into Nushi: a second history that drifts (ADR 0008).
- Refusing a session open elsewhere for every agent: Claude and Ante handle two writers, and Nushi doesn't decide how agents are run.

## Amendment (2026-11-09): finding a session by what was said
The list names sessions by title only; the request was to find the one to open by what was said in it.
- **The title filter** at the top of the list narrows the sessions loaded so far, case aside, in the app. It doesn't load further pages itself: each page starts the agent (about a second), and the search below reads every transcript anyway; "More" still loads them.
- **The search** (`SearchAgentSessions`), after a pause in typing or Enter, reads the agent's own transcripts on this machine, each time (no index): Claude's top-level `projects/<folder>/<id>.jsonl` (`claudehistory`), Codex's `sessions/` rollouts (`codex`), each agent's reader in its package's `Local` behind `chats.SessionSearcher`. Only what the user and the agent said is matched (the user's text, claude's command tags as typed; the agent's text blocks): not tool calls or their output, thinking, meta records, context the CLI adds in the user's place, or compaction (a raw match finds a common word in nearly every transcript). Nor Nushi's notes before a user's message (amended 2026-11-23): chats hands each reader the transcript's own unnoting (`SessionSearch.Unnoted`), and a listed or found session's title goes through it too, so no agent's reader knows the notes' shape. Plain text, case aside, whitespace matching any; no patterns. It leaves out what the list leaves out, by the same rules (chats', forks, subagents'), newest first, 50 at most, 10 s at most; each hit has the text around its first match and a count. Other agents have no search; their titles still filter.
- A cheap test of each raw line comes first (the query's longest run of plain ASCII, case aside; records that can't be a message), so a line is decoded only when it may hold a hit; a line over 8 MB is passed over unread.

Consequences: a search reads up to the whole of an agent's history (gigabytes; measured on fixtures at about 1 GB/s a core, several files at once); a new CLI version can change what counts as said (`docs/facts/`). Considered: an index (a second copy of every transcript to keep current, ADR 0008), and grepping raw lines (it matches tool output, nearly every file).

Amended 2026-11-25: Claude's user text is matched as its replay shows it, through claude-acp-go's own cleaning (`sessions.UserText`), not a copy of it: a command the replay leaves out (`/compact`, `/context` and the like) isn't found, prose beside a command's tags is, and a tag runs only to its own closing tag. A `!` command still reads as typed and its output is passed over, as the app shows a run.
