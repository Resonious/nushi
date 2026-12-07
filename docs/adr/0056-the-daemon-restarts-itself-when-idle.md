# 0056. An older daemon restarts itself into the bundled one once nothing runs

Status: accepted, 2026-10-28. Amends [0004](0004-connect-over-unix-socket.md) (the blocking screen), [0013](0013-app-starts-its-daemon.md) (the app never restarts a daemon by itself) and [0055](0055-releases-and-the-homebrew-cask.md) (upgrades offer Restart daemon).

Amended by [0098](0098-the-daemon-runs-a-folders-dev-servers.md): a running dev server holds the restart as a terminal running a command does, and ends with the daemon.

Amended by [0109](0109-update-runs-homebrew.md): an update's install holds the restart until Homebrew is through.

Amended 2026-11-24 by [0004](0004-connect-over-unix-socket.md)'s API floor: the app works as usual while it waits only for a daemon at or above `apiFloor`; one below it gets the blocking screen, and the pings ask every older daemon to restart once idle, so the screen clears by itself (one older than API 77 refuses, and waits for Restart daemon). The screen hides the chats, so it says what the restart waits for, and its Restart daemon asks first, as Restart now does.

## Context
An upgrade (Homebrew's, or `make install`) leaves the running daemon and its chats alone (0055), and the app then asked the user to click "Restart daemon" after every one: "Why is a daemon reset always required?" A restart stops agents mid-turn and ends terminals, so doing it blindly loses work; doing it when nothing runs loses nothing that a sleep wouldn't (chats reopen through `session/load` on their next message).

## Decision
- **The app asks; the daemon waits.** While the app bundles a newer daemon than the one running (by API version, or the same API and a later program time, so an older copy of the app open at once never takes the daemon back), and the daemon knows how (API 77), each ping (every 2 s) also calls `RestartWhenIdle`. An ask lapses after 15 s unless repeated, so a daemon whose app quit keeps running: only the app starts the new one. Mac-only, never a device's channel.
- **Idle** is what sleep needs, across every chat (side chats too) but without the idle time: no turn running or reopening, nothing waiting on a permission or a question, nothing queued (the queue lives only in the daemon), no background command or subagent running, no throwaway fork. A chat open between turns is idle. And no terminal runs a command (a program other than its shell in the foreground): terminals end with the daemon, so it waits for them rather than kill a build or a server; one at its prompt loses only its scrollback.
- **No gap between the check and the exit.** `chats.Rest` checks every chat, sets a flag that makes `Prompt` refuse (checked under the chat's lock, which a prompt holds until its turn has started or it's queued), and checks again; anything that started meanwhile clears the flag and the wait goes on. Checked every second. A refused prompt is `Unavailable` ("restarting"): the app's `sendPrompt` waits for the new daemon's build (a minute at most) and sends it again, so a message sent in that moment goes to the new daemon rather than being held in a queue that would die with the old one.
- **Order of the stop.** The chats' agents and the terminals close first, while the socket still answers (prompts refused); then the socket closes. The app starts the bundled daemon only when a ping fails, so the two never run at once.
- **While it waits the app works as usual**, even when the daemon is behind on the API: what runs must stay visible and answerable, or a permission card would hold the restart forever. Calls the older daemon lacks fail as errors for those minutes. A bar says "Nushi will update its daemon when the chats are idle." with Restart now (which asks first when it would stop something); while the daemon is gone, "Starting the new daemon…". A daemon below the app's API floor (0004; until 2026-11-24, older than API 77) keeps the blocking screen and its Restart daemon button.
- The phone does nothing: its channel drops with the old daemon, and the next call dials the relay again and reaches the new one.

## Consequences
- After an upgrade the daemon restarts within about a second of the last turn ending (the app starts the new one within about 2 s more); no click is needed.
- A chat that stays busy or waits on an answer for hours holds the restart that long; Restart now is the way out.
- A held queue (after a stopped turn) holds it too, until it is sent or emptied.

## Alternatives considered
- Holding a prompt that comes in the moment of the restart in the queue: the queue isn't stored, so it would have to be, for one rare case.
- The daemon starting its successor itself: an app-less restart, but two launchers (the app also starts one when none answers) race for the socket.
- Restarting with terminals running commands: kills builds and servers the user started.

**Amendment (2026-11-24): a wake is refused as a prompt is.** `WakeChat` (API 146) starts a sleeping chat's agent, so once `Rest` has said every chat is quiet it is refused too (`Unavailable`, reason `restarting`), and the app's `wakeChat` asks the new daemon as `sendPrompt` does. A wake taken then would start an agent the restart stops, and a chat last used long before would be asleep again on the new daemon with nothing said.

**Amendment (2026-12-02): a background task's end holds until the agent's answer.** When a background command or subagent of Claude's ends by itself (completed or failed), claude runs a turn of its own on the result, but its first step comes seconds after the end, and the chat read as quiet in between: a restart that polled then stopped the agent with the result delivered and unanswered, and a resumed claude doesn't run that turn (`docs/facts/claude.md`), so the result waited for the user's next message. Such an end now holds the chat as working (the bar's "working") until the next turn starts (the agent's own, which then holds until its end, or the user's) or 30 seconds pass with nothing from the agent (`answerQuiet`, `internal/features/chats/answering.go`), so a task that gets no answer never holds the restart for good. A stopped task gets no answer and holds nothing. Auto-sleep, Move and rewind wait the same way.

**Amendment (2026-12-07): an archived chat holds no background work.** A hold names only what really runs. An archived chat's agent is stopped (an archived side chat's session is closed), so a workflow, subagent or background command its transcript still shows running runs nowhere the restart could stop: such a chat no longer holds it. Its terminals and a queue it kept still do. The case came from a side chat archived while its chat's workflow ran: its copy of the launching call read as running for good (a fork's copy now shows the run ended, followed in the chat it came from), and the bar waited on "Side chat of" the chat with "in background: Workflow".
