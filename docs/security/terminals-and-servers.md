# Terminals, code blocks and dev servers

Running a code block, a `!` command's terminal, what terminal output can do, launch files and dev servers.

Back to the [security notes](../security.md): the trust model, the other pages and how to add an entry.

### Agents' dev server tools

Claude and Codex can list, start, stop and read dev servers through Nushi's MCP server. The Mac only. An agent could try to run a command the user never saw, or one that changed after the user said yes.

- **Runs:** only an entry of a launch file, named by its name. Never a command.
- **Sends:**
  - `preview_logs` gives the agent its server's output as plain text.
  - A refusal is fixed text.
  - A failure that quotes the launch file or the output reaches the agent alone.
  - What the agent sends never reaches the log.
- **Limits:**
  - The tools are `preview_list`, `preview_start`, `preview_stop` and `preview_logs`.
  - A tool names an entry by a name of ADR 0095's pattern: 64 bytes, no NUL.
  - The tools list no annotations, so the harness asks before each call.
  - The ask's card shows the command the entry runs, resolved as the start runs it.
  - Each part of that command is quoted, with control and bidi characters escaped (`Item.server_command`).
  - The start that follows runs only that entry as the card showed it, by its hash.
  - The hash is kept per ask until the user answers.
  - A refused or cancelled ask holds nothing.
  - The first allowed ask of the chat and name holds its start.
  - The start is refused once if the file changed the entry in between.
  - The start is also refused once if the card said no entry could run.
  - The card's entry is the one the call's raw input names, not its shown input.
  - In the shown input, a name that looks secret is masked.
  - A name no entry can have holds every start of the chat to "no entry".
  - A masked name counts as such a name when only the mask is left, as on Codex.
  - So an allowed card never starts an entry it didn't show.
  - The tools read their arguments' keys as written (`tools.Decode`), as the app does. So the row and the card show the value the daemon checked.
  - `preview_logs` gives 500 lines and 32 KB at most.
- **Not covered:**
  - With the tool allowed for good, or in Bypass mode, an agent runs any entry of the launch files unasked.
  - It can write those files itself. This is the same reach its Bash has under the same allow.
- **See:** [ADR 0100](../adr/0100-agents-run-dev-servers-and-their-logs-show.md), [ADR 0095](../adr/0095-dev-servers-come-from-launch-files.md), `internal/features/servers`.

### Starting a dev server

A launch file's entry is a command the repository names. It runs only on the user's ▶ in the Servers menu. The Mac only.

- **Reads:** the entry from a [launch file](#launch-files), and the login shell's `PATH` and environment.
- **Runs:**
  - The command runs directly, with no shell.
  - It is found on the login shell's `PATH`.
  - The program the row names is the one that runs. Both use one resolution, on the entry's own `PATH` too.
  - It runs as you, in its `cwd`.
  - The `cwd` is checked again just before the start (`CheckCwd`).
  - It runs on a terminal of the daemon's, in a session of its own.
  - Its environment is the login shell's, secrets included.
  - On top go `FORCE_COLOR`, the entry's `env` and `PORT`.
  - An entry with `noPort` gets no `PORT`, and its port is never dialed.
- **Limits:**
  - The row shows the command before it runs: the command, its folder, and its `env` in the tooltip.
  - `NODE_OPTIONS`, `PATH`, `DYLD_*` and `LD_*` are marked on the row, because they change what a command runs.
  - An entry whose `env` has an empty name, or a name with `=` or NUL, is refused. Such a name would set the variable before the `=` unmarked.
  - `StartServer` takes a chat, an entry's name or place, and the hash of the entry as its row showed it.
  - The hash covers command, args, `cwd`, `env`, port and `noPort`.
  - `StartServer` never takes a command, so the API runs nothing a launch file doesn't name.
  - A start is refused if the file changed its entry since it was listed, until the user looks again. An example is an agent rewriting the file under the open menu.
  - The four server calls are `macOnly`: refused on every server but the local socket's. So a paired device can neither list nor run one.
  - Its port is free when no connection to 127.0.0.1 or ::1 is taken on it.
- **Not covered:**
  - A server is ready once something answers on its port, whoever that is.
  - There is no check that the listener is among its processes. An agent's `show` opens any loopback page anyway (ADR 0100).
- **See:** [ADR 0098](../adr/0098-the-daemon-runs-a-folders-dev-servers.md), [ADR 0100](../adr/0100-agents-run-dev-servers-and-their-logs-show.md), `internal/features/servers`.

### Dev servers started again after an update's restart

After an update restarts the daemon, it starts the servers that were running, unasked. The Mac only. A stale or changed record could run something the user didn't choose. This is issue 71.

- **Reads:** `servers-kept.json`, which the next daemon reads and removes as it starts.
- **Writes:**
  - `servers-kept.json` (0600, the data folder).
  - It holds each running server's folder, chat, entry name and hash. A nameless entry gets its file and place instead of a name.
  - It never holds a server's command, environment or output.
  - The log has counts and kinds only.
- **Runs:** each server, unasked, only as the user's ▶ would run it.
- **Limits:**
  - A running server still holds the daemon's own idle restart (ADR 0056). So the daemon never stops one by itself.
  - The file is written only when the daemon stops while the app asks for that restart, or for the restart itself.
  - The app asks while the update bar shows: its Restart now, or Restart daemon then.
  - The ask lapses 15 seconds after the app's last.
  - A stop with no update asked for writes no file. Examples: Restart daemon otherwise, a logout.
  - The app's deletion and a crash write no file either.
  - The next daemon starts nothing from a file written more than 2 minutes before or after its start.
  - It starts the same entry, by its hash. An entry the file changed meanwhile isn't started, and its row says so.
  - It starts in a folder an unarchived chat still has. The chat is the one it was started from, else that folder's first.
  - It starts only if the trust card would show nothing for that chat's agent now (`trust.Service.Check`).
  - A check that fails, or an agent Nushi doesn't know, counts as untrusted, and the row says so.
  - `CheckCwd`, the program's resolution and the port are found as on any start.
  - No tab is opened.
  - A server an agent started, with its harness asking the user, comes back the same way. The user's earlier yes, to that entry as it was, is what runs it again.
- **Not covered:**
  - A logout or shutdown while the update bar shows can't be told from Restart now. It keeps the servers too.
  - The 2-minute limit bounds it.
- **See:** [ADR 0098](../adr/0098-the-daemon-runs-a-folders-dev-servers.md), [ADR 0056](../adr/0056-the-daemon-restarts-itself-when-idle.md), `internal/features/servers`.

### Launch files

A folder's `.agents/launch.json` and `.claude/launch.json` are repository text naming commands to run. The dev servers below start from their entries. Nushi only reads them. Nothing here runs, opens or sends anything.

- **Reads:**
  - The two files, through an `os.Root` of the folder.
  - For a worktree with neither file, through an `os.Root` of the main checkout's folder.
  - Regular files only.
  - Each is parsed into typed entries.
- **Limits:**
  - A file is 1 MiB at most.
  - An entry's `cwd` must be a folder inside the folder, through no link out of it.
  - The `cwd` is checked when read, and again by `CheckCwd`. The starter is to call `CheckCwd` just before running the command.
  - A `url`'s host is mapped as a browser maps it: IDNA, IPv4 number forms. So a full-width localhost can't dodge the bare-origin rule.
  - An entry's `"nushi"` object is read as two booleans, `noPort` and `noTab`, and nothing else.
  - Names are repository text too. A name outside this pattern is for its own row only, addressed by index:

    ```
    ^[A-Za-z0-9][A-Za-z0-9:_.-]{0,63}$
    ```

  - An entry's problems and a file's errors are fixed words that never quote the file.
  - A syntax error gives its line and column only.
- **See:** [ADR 0095](../adr/0095-dev-servers-come-from-launch-files.md), `internal/launchfile`.

### What a terminal's output can do

A chat's terminal shows output Nushi doesn't control, such as an ssh host, curl or a remote log. That output must not get answers it could read back.

- **Sends:** no answer the output could read back.
- **Writes:** the clipboard, over OSC 52, for tmux's and nvim's yank.
- **Limits:**
  - A title report (CSI 20/21 t) isn't answered.
  - A clipboard read (OSC 52's `?`) isn't answered.
  - A clipboard write over OSC 52 works only while its terminal is focused.
  - The dev servers' logs drawer neither reads nor writes the clipboard (ADR 0100).
- **See:** [ADR 0022](../adr/0022-the-daemon-owns-terminals.md), [ADR 0100](../adr/0100-agents-run-dev-servers-and-their-logs-show.md), `app/lib/terminals/terminal_session.dart`.

### Running a code block

▷ on a shell block in an agent's message types the block into one of the chat's terminals. The Mac only. A block could hide what it really runs, or its output could leak secrets to the agent.

- **Runs:**
  - The block as the agent wrote it, with a `$ ` or `% ` prompt taken off.
  - It is typed into your own login shell's session, in the chat's folder or worktree.
  - The shell runs it as if you'd typed it: your shell's history, aliases and functions included.
  - It runs only on your click, never on the agent's say.
  - The block you click is what's typed, and you can read it first.
- **Sends:**
  - Output reaches the agent only inside a message you send.
  - A run that ends on its own puts a card in the box: its command, exit and line count. ✕ drops it.
  - The message carries the command and the last 400 lines, 32 KB at most, after your text.
  - They go as bare tags: `<bash-input>`, `<bash-stdout>`, `<bash-stderr>`, `<bash-exit-code>` (ADR 0084's amendment).
  - A run you stop sends nothing: its ✕, or ⌃C, exit 130.
  - A run still running sends nothing.
  - What it prints, secrets included, goes to the agent as printed. Nothing is masked.
- **Reads:** the terminal's output, for the shell's OSC 133 marks, only to find where the run's output starts and ends.
- **Limits:**
  - A block holding a control character, but tab and newline, has no ▷. Typed, it would be a key: ⏎, ⌃C, ⌃U, an escape.
  - A block holding a bidirectional override has no ▷. It would show in another order.
  - Either would run something other than what shows.
  - A tab or several lines go in as a bracketed paste. Into bash, lines go one by one.
  - The tab used is the one it ran in last, or the panel's.
  - That tab is used only while its shell sits at a prompt. Else a new tab is used, not shown.
  - It never uses a command's terminal: one a `!` runs. That has no prompt, and shows no program while ssh or a REPL runs there.
- **Not covered:** what a shell or program prints can forge the OSC 133 marks. At worst that ends the run early or cuts its output wrong.
- **See:** [ADR 0084](../adr/0084-a-code-block-runs-in-your-terminal.md).

### A command's terminal

A message starting with `!` in the box runs that text in a new terminal. The desktop app only. The command could hide what it runs, keep running unseen, or leak secrets to the agent.

- **Runs:**
  - The daemon starts your login shell running that text: `<shell> -l -c <command>`.
  - On Windows it starts the default profile's shell with its own command flag: `-Command`, `/d /s /c` or `-c`. Else PowerShell.
  - It runs on a PTY like any terminal, in the chat's folder or worktree.
  - It has a chat terminal's environment: the daemon's, without `NUSHI_*` and `NUSHID_*`. Secrets your login shell sets are included.
  - It has no pager, so `git log` prints in full and ends. See the values below.
  - It runs as you, with no sandbox and no check by the agent's mode. It is your own act, as typing in a terminal is, never the agent's.
  - The API call is `OpenTerminal` with `command` (API 143).
- **Sends:**
  - What it prints goes to the agent only with the next message you send.
  - It goes as printed, nothing masked, cut to the kept size: the last 400 lines, 32 KB at most.
  - It goes as bare tags.
  - A command stopped by the card's ✕, or by ⌃C in its terminal (exit 130), sends nothing.
- **Limits:**
  - These commands are refused, so a carriage return, an escape or text shown in another order can't hide what runs behind what shows:
    - a command of only spaces
    - one over 65,536 bytes
    - one that isn't UTF-8
    - one holding a control character other than tab and newline, as Claude Code refuses them for its `!`
    - one holding a bidirectional mark or override, as ▷ refuses a block holding one
  - The command is never logged. The log says only that a terminal has one.
  - It ends when the command does.
  - A restart of the daemon waits for it, as for a terminal's running program.
  - Restart starts a plain shell in its place, never the command again.
  - The app follows the terminal for its output.
  - The app closes it when the command ends, unless you have seen it. Seen means opened from the card, or its tab shown in the open panel.
  - The card's ✕ drops the card and stops the command.
  - To a terminal you have seen, ✕ sends ⌃C.
  - Else ✕ closes the terminal: hung up, then killed after a short grace. So what ignores ⌃C (less, ssh, a REPL) doesn't run on unseen.
  - The app's box runs one only on your send key or Run, never on the agent's say (ADR 0148).
  - The phone's box and a side chat's have no command mode.
- **Not covered:** any client with the token, a paired device included, can open a command's terminal. It can already open a terminal and type into it (ADR 0022).
- **See:** [ADR 0148](../adr/0148-a-message-starting-with-bang-runs-a-command.md), [ADR 0022](../adr/0022-the-daemon-owns-terminals.md).

Pager values:

| Variable | Value |
| --- | --- |
| `PAGER` | `cat` |
| `GIT_PAGER` | `cat` |
| `MANPAGER` | `cat` |
| `SYSTEMD_PAGER` | empty |

### Command cards in the transcript

The transcript reads the `!` command tags back as cards. Output can hold the tags' text, so a card's look can be forged.

- **Not covered:**
  - An output can hold a whole closing tail, a blank line and a next command's start. An example is a `cat` of a crafted file.
  - It then shows as a second card in your bubble: a command you never ran (`! rm -rf ~`).
  - Only the look is forged. The agent gets the same bytes either way, as it would from Claude Code's own `!`.
  - Nothing runs.
- **See:** [ADR 0148](../adr/0148-a-message-starting-with-bang-runs-a-command.md).

### Launch file watcher

`internal/launchwatch` watches the launch files only to say a folder's servers changed. It never reads them.

- **Reads:**
  - A stat of the files: their size, time and inode. A change is told by these, never by reading the files.
  - The menu's own list reads the files, as it always has.
- **Limits:**
  - It watches the two files, their folders and the folder itself.
  - It watches only the last eight folders whose Servers menu was listed.
  - On macOS it uses kqueue's vnode events, on handles opened `O_EVTONLY`.
  - On Linux it uses inotify.
  - On Windows it watches nothing.
- **See:** [ADR 0095](../adr/0095-dev-servers-come-from-launch-files.md), `internal/launchwatch`.

### Stopping dev servers and the process record

A stop ends the processes it has seen under a server's terminal. After a crash, the next daemon stops what was recorded. The Mac only. A process that only reuses a pid must be spared.

- **Writes:**
  - `processes.json` (0600, the data folder) while the servers run.
  - It holds their pids, groups and start times, for the next daemon to stop after a crash.
  - It also holds, for each chat's agent, what a clean stop of that agent would end.
  - The agent part is read as the agent starts and each minute after.
  - It covers the agent's own process group, and every process below an agent stopped by signal (opencode).
- **Runs:**
  - A stop sends SIGTERM to the terminal's foreground group.
  - It then hangs the terminal up.
  - Then it ends what's left of the processes seen under it, a child that `setsid` out of it too.
  - Processes are matched by pid and start time, so a pid used again is spared.
  - The next daemon stops what of either part still runs as the same process: pid and start time.
  - It stops what the older `servers.json` lists the same way.
- **Not covered:**
  - A background command Claude or Ante left running leads a group of its own. It outlives a stop (ADRs 0032, 0130) and isn't recorded.
  - So a crash ends no more than a stop would.
  - What an agent started since the last reading isn't recorded either.
- **See:** [ADR 0098](../adr/0098-the-daemon-runs-a-folders-dev-servers.md), [ADR 0032](../adr/0032-idle-chats-sleep.md), [ADR 0130](../adr/0130-claudes-task-status-ends-a-background-command.md), `internal/features/servers`.

### Dev server output and logs

A server's output can hold secrets and escape codes. It stays in memory and is drawn read-only. The Mac only.

- **Writes:** no output. It stays in the daemon's memory, never logged or written.
- **Sends:** `WatchServerLog` sends the output only to this computer's app (`macOnly`).
- **Limits:**
  - While a server runs, its output is the terminal's scrollback.
  - For 5 ended servers a folder, the daemon keeps the last 256 KB as written.
  - With it go the last 200 lines, 32 KB, as plain text for the server's row.
  - The logs drawer draws the output read-only.
  - It opens no link and lets no escape act on the app.
  - It neither reads nor writes the clipboard (ADR 0100).
  - The log has ids, pids and counts only. Never a name, a command or output.
  - A refused start is logged by its kind alone (`StartError`, `tools.Logged`), since its text quotes the entry.
- **See:** [ADR 0098](../adr/0098-the-daemon-runs-a-folders-dev-servers.md), [ADR 0100](../adr/0100-agents-run-dev-servers-and-their-logs-show.md), `internal/features/servers`.
