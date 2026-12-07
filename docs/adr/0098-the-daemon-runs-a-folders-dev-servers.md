# 0098. The daemon runs a folder's dev servers

Status: accepted, 2026-11-07. Amends [0056](0056-the-daemon-restarts-itself-when-idle.md) (a server holds the restart).

Amended by [0100](0100-agents-run-dev-servers-and-their-logs-show.md): a chat's agent lists, starts, stops and reads its folder's servers by name through Nushi's tools (never by command), the harness's card showing the command the entry runs; a server's output streams to a logs drawer; the phone gets neither.

Amended 2026-11-24: the record of running servers' processes is `proctree.Record`, in `processes.json`, which also holds what a clean stop of each chat's agent would end (its process group; everything below an agent stopped by signal), so the next daemon stops a crash's leftovers of both; a `servers.json` an older daemon left is swept too. The rest holds.

Amended 2026-11-24 (Ready, Ports): a server is ready when the dial and the HEAD succeed, whoever answers; the check that the port's listener is in the server's process tree is gone, with `internal/listeners`. It failed servers whose port a process outside the tree answers (Docker Desktop's and OrbStack's port proxies, a root `docker-proxy` the user can't list) and guarded nothing: since ADR 0100 an agent's `show` opens any loopback page, and the port was dialed free just before the start, so only a program binding it in between was caught. With `autoPort` false a taken port fails "port N is in use", naming no holder. Spotting servers (Consequences) would bring a listener reader back, sized for itself.

Amended 2026-12-07 (issue 140, ADR 0095's `nushi` object): a server with `noPort` gets no port, no `PORT` and no dial; it is running from its start until its program ends. A port only guessed (the 3000 an entry naming none falls back on) is still offered and dialed, but no answer there after 180 s shows muted, "No answer on guessed port 3000", not as a warning: the guess may be what's wrong. A server with `noTab` opens no tab on its start, the user's or the agent's; a click on its name still does.

Amended 2026-12-07 (issue 71, `servers_changed` on a launch file's change): the daemon watches the launch files of the last eight folders listed (`internal/launchwatch`: kqueue on macOS, inotify on Linux, no timer) and sends the folder's `servers_changed` when one is made, written, saved by rename or removed, so an open menu lists it again.

Amended 2026-12-07 (issue 71, started again after an update's restart): a running server still holds the idle restart, so the daemon never stops one by itself. When the daemon stops while the app asks for that restart (the update bar's Restart now, or Restart daemon while the bar shows), it keeps its running servers in `servers-kept.json`, and the next daemon, started within 2 minutes, runs each again as it was (the entry's hash), from a chat still in its folder and only while the folder passes the trust card's check for that chat's agent, opening no tab; a changed entry or an untrusted folder leaves the row failed, saying why. A stop with no update asked for (Restart daemon otherwise, a logout) and a crash keep none. A server comes back as a new process: its output and its row's past are the old daemon's, and go with it. The Consequences' "after a restart the user presses ▶ again" no longer holds for that restart; D7's worry (dependencies changed by the update) is the user's to see on the row, as after any start.

## Context
Claude desktop's Servers button was asked for: the dev servers a project configures (its launch files, ADR 0095) listed beside the browser tab (ADR 0094), each run and stopped from its row, its page opening beside the chat. Claude desktop runs them in its app and gives its agent `preview_*` tools; Nushi's app comes and goes while the daemon keeps chats and terminals, and six agents run there, four without MCP. Design and review: the browser design's D7 and D10 (docs/facts/claude.md has what Claude does).

## Decision
- **The daemon runs them** (`internal/features/servers`), only on the user's ▶: the Mac's calls `ListServers`, `StartServer`, `StopServer`, `StopAllServers` (macOnly, and the Mac's socket checked, as `WriteChatFile`), a `servers_changed` event naming the folder. No call takes a command: `StartServer` names an entry by name or place, with the hash of the entry as the row showed it, and is refused when the file has changed it since. Entries are read afresh from the chat's folder (or worktree, or the main checkout's) on each list.
- **A server is keyed by folder and entry name** with a stable id: the chats in a folder share it, each worktree has its own, five run in a folder at most, and starts of one entry at once are one server. Its config hash says when the entry changed since ("restart to apply").
- **Spawned like a terminal's program, without the shell**: on a pty (`internal/terminal`), the argv as the entry resolves it, the executable from the login shell's `PATH`, its environment plus `FORCE_COLOR=1`, the entry's `env` and `PORT`, in `cwd` checked again just before.
- **Ports by dialing**: a port is taken when a connection to 127.0.0.1 or ::1 is; a reservation holds one until the server answers or ends. `autoPort` true or unset scans 20 past and rewrites `--port`/`-p` (and `PORT`); false fails, naming the holder (`internal/listeners`).
- **Ready** when a dial (100 ms backing off to 1 s) and an HTTP HEAD (2 s; any answer, or a TLS error) succeed, and the port's listener is in the server's process tree, else it fails "another program answers on port N" (skipped where listeners can't be read). Ending before that fails with its last lines; 180 s without an answer is running, "not answering".
- **Stop**: SIGTERM to the pty's foreground group, the terminal's hang-up, then what's left of the processes seen under it (pid and start time), a `setsid` child included. Each end records who (the user, Nushi) and the exit; an ended server keeps 200 lines / 32 KB, five a folder.
- **The folder owns it**: it stops once no unarchived chat has that folder (events followed as terminals follow them, moves too); a worktree with a server isn't removed by a move (`inUse`), and Delete or a worktree's removal stops its servers first.
- **A running server holds the idle restart**, as a terminal running a command does (ADR 0056), and the daemon's stop ends every one. Their processes are recorded (`servers.json`, `atomicfile`) so the next daemon stops a crash's leftovers; nothing is started again.
- **The app**: a Servers button left of the browser tab's ⋯, its menu Claude's (rows with the command, ▶, ■, a spinner, failures; Stop all servers; Add server, which puts a request to write `.agents/launch.json` in the box, unsent). The user started it, so its page opens beside the chat once it answers, ADR 0068's "the agent never moves the user" untouched.

## Consequences
- A server left on all day holds a daemon update until stopped, as a terminal's command does; Restart now is the way out.
- After a crash or a restart the user presses ▶ again.
- Agents can't list, start or check servers; they run their own through Bash.
- Later (docs/roadmap.md): the agent's `preview_*` tools and `show {url}`, a logs drawer, the phone, spotting servers an agent or a terminal started, the package.json scan with Use this, starting them again after a restart, the details panel's widget.

## Alternatives considered
- Servers in the app (Claude desktop's way): they'd die with the window, and the phone and a later agent tool would have no one to ask.
- Recording what ran and starting it again after a restart (the design's D7): an update would restart a server whose dependencies changed, unasked; holding the restart is what terminals do, and simpler.
- Through the user's shell (`sh -c`): one more layer of the repository's text to quote, and Claude desktop spawns directly.
- A listen probe for free ports: macOS lets Go's SO_REUSEADDR bind beside another listener (what was seen is in `ports.go`'s comment).
