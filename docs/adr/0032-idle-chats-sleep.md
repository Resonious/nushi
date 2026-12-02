# 0032. Idle chats sleep

## Context
Every chat that has been opened keeps its agent running until it is archived or the daemon stops. A Claude chat costs about 240 MB (its adapter and the `claude` CLI), so a day of chats leaves gigabytes idle ([docs/history/perf-2026-10.md](../history/perf-2026-10.md)).

## Decision
- A chat can sleep: its agent stops as for Archive, and the chat stays where it is with its transcript. Opening it doesn't wake it; a message, or anything else that needs the agent (a side chat, rewind, a picker, the context breakdown), reopens the session through `session/load`, as after a daemon restart.
- Chats sleep on their own once idle for a while (30 minutes by default; off, or another time, in Settings, kept by the daemon), but only when nothing is lost: no turn runs or waits on the user, nothing is queued, no background command or subagent runs, no side chat is open, and nothing moves, rewinds or reopens it. A chat open on screen sleeps too; its terminals stay (they are the daemon's).
- Only an agent that says it can load sessions (`loadSession`) sleeps; one that can't has no Sleep.
- Waking puts the options it had back (model, effort), since an agent may reopen a session on its defaults (Claude does); since 2026-10-28 the chat's picks, kept on disk, as on every open ([0060](0060-a-chat-keeps-its-picks.md)).
- A chat whose reopen failed isn't asleep (amended 2026-10-26): it says it couldn't start, and its one notice says why with what helps (Set up… for an agent not set up or installed, Move… for a folder that's gone, else Try again). Showing it (picking it, the app coming to the front) tries again, once a show, unless what stopped it still holds; an agent set up, or found ready by Settings › Agents, lets its chats that failed for that try again, each when it's next shown, never all at once in the background. The notice goes once the chat runs.
- After a daemon start, a chat last used (a message or a turn's end) more than an hour before it, or more than the sleep time if that is shorter, stays asleep when shown, as a slept one does (amended 2026-11-19): clicking through old chats to find something no longer starts their agents. Its transcript shows from its copy; one without a copy, and one of an agent found not to load sessions, reopens when shown as before. The window is measured from the daemon's start, so the chat the user was in the middle of is ready however late they come back.
- A sleeping chat can be woken without a message (amended 2026-11-24, API 146): the chat's Wake, in Sleep's place in its menus, reopens the session as a message would and sends nothing (`WakeChat`), for a slept chat and an old one left asleep after a daemon start alike. It shows as any reopen does (busy while it opens, the reopen-failed notice when it fails); an awake chat's wake does nothing, an archived one's is refused.

## Consequences
- The first message after a sleep waits for the agent to start and replay the session (about a second or two).
- A chat not opened since the daemon started counts as asleep.
- Background commands Claude started outlive it, as after Archive; a chat with one still running doesn't sleep on its own. (No longer true from Claude Code 2.1.334: see the amendment of 2026-12-02.)

## Amendment (2026-12-02): background work stops with the agent
Claude Code 2.1.334 kills its background commands, Monitors and subagents as its agent stops (`docs/facts/claude.md`), so a sleep ends them; they no longer outlive it. A chat doesn't sleep on its own while one runs (a Monitor's watch included, followed as a background command since this date), nor in the short wait for the agent's answer to a task that just ended by itself (ADR 0056's amendment of the same date). Sleep, Reload and Archive still stop them when the user confirms; the chat's record keeps what was cut short, and its next reopen names them in one notice, sending the agent nothing.
