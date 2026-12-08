# Agents

Nushi runs eight coding agents over the [Agent Client Protocol](https://agentclientprotocol.com): Claude, Codex, Ante, oh-my-pi, OpenCode, Pi, PiG and Freehand. Each is your own CLI, with its own login, settings and history: Nushi offers the ones you have installed, and never brings a copy of one ([ADR 0037](adr/0037-agents-you-set-up.md)).

## Finding them

Settings › Agents shows each agent as Nushi finds it on your login shell's `PATH`: its version and path, or "Not installed". Finding them asks each CLI its version (and Claude whether it's signed in), run as you with nothing denied, as a chat runs it, for 10 s at most ([ADR 0037](adr/0037-agents-you-set-up.md)'s note of 2026-11-08). Nushi changes nothing itself; a CLI may write what it writes whenever it starts.

## Their environment

Agents start with your login shell's environment, as a new terminal has it, however the daemon was started ([ADR 0048](adr/0048-agents-start-with-the-login-shells-environment.md)).

- The daemon runs your shell (fish, zsh, bash…) as a login, interactive shell and reads what it exports, fish's universal variables included. The daemon takes it as its own too, so what it runs itself (`claude mcp`, `gh`) finds the same programs and folders as the agents. Agents' own folders (`CLAUDE_CONFIG_DIR`, `CODEX_HOME`, `ANTE_HOME`, `OPENCODE_CONFIG_DIR`, `PI_CODING_AGENT_DIR`, `FREEHAND_HOME` and the like) are looked up in it each time Nushi reads their history, skills, trust or MCP servers, never kept from the start.
- It reads it again when you open Settings › Agents (if it's over a minute old) or press Reload there. A variable you add reaches the agents started after that, with no restart; a chat whose agent runs keeps what it started with.
- The last line of Settings › Agents says when it was read, or why it couldn't be ("Couldn't read your shell's environment: fish took over 5s"). Agents then get the last one read, else what your shell exports as a plain login shell (`-l -c`, without `.zshrc` or fish's interactive blocks), else what the daemon was started with.
- While it's read, `NUSHI_RESOLVING_ENVIRONMENT=1` is set, so your config can skip what only a terminal wants: `if not set -q NUSHI_RESOLVING_ENVIRONMENT; …`.
- Nushi never logs or writes down the values, and gives them only to the agents' processes.

## Each agent

### Claude

Nushi runs your `claude` through its own ACP agent, `nushid claude-acp` ([ADR 0066](adr/0066-claude-through-nushis-go-agent.md)): no Node and nothing to set up once `claude` is on your login shell's `PATH`. It uses Claude Code's own login and settings. Until 2026-11-04 Claude ran through the Node adapter, claude-agent-acp; chats from then reopen and resume as they were, and the adapter Set up installed is removed.

- **Code review.** Claude's `/code-review` reports its findings as a card in the transcript (Nushi sets `CLAUDE_CODE_REPORT_FINDINGS` for Claude Code). A review that writes them as JSON gets the same card, with Show JSON. A row opens to how the finding fails; its `file:line` opens the chat's Changes at that line, or the file as it is when it isn't changed.
- **Ultracode**, in the ⋯ menu under the box, turns on Claude Code's standing multi-agent workflows for the chat. It's off by default; "Ultracode" shows beside the model while it's on. Changing it reopens the chat's session (a second or so), so it waits for a turn to end. The word "ultracode" in a message opts just that turn in, as in the terminal.

### Codex

Nushi runs your `codex` through `@agentclientprotocol/codex-acp` 2.12.1, set up the same way (about 2.5 MB).

- It uses Codex's own login or config (`$CODEX_HOME`, else `~/.codex`): sign in with `codex login`, or name a provider in `config.toml`. [Codex config](user/codex-config.md) has one for Fireworks.
- **Sign in from Nushi.** When Codex isn't signed in, starting or reopening a chat shows **Codex isn't signed in** with **Sign in with ChatGPT**: Codex opens your browser for its own ChatGPT login, and once you've finished there the chat starts. **Cancel** stops the login. Nushi offers only the ways an agent signs itself in, never an API key, and never sees your password ([ADR 0145](adr/0145-agents-sign-in-through-their-own-login.md)). Any ACP agent that lists such a way gets the same.
- A provider's key comes from the environment, which agents get from your login shell (above).
- A Codex chat resumes in a terminal with `codex resume <session id>`.
- **Preview: Codex without Node.** A Go agent for Codex ([codex-acp-go](https://github.com/afrase/codex-acp-go), run as `nushid codex-acp`) talks to Codex's app-server directly, so Codex needs no Node and no Set up: when npm installed your `codex`, it runs the native program inside it, not npm's Node launcher (about 14 MB less a chat) ([ADR 0142](adr/0142-codex-through-nushis-go-agent.md)). It is off by default: turn on **Run Codex without Node** under Codex in **Settings › Agents** to try it. Chats use it from their next start (a new chat, or one reopened or woken); a chat already running keeps its agent, and nothing needs a restart. Chats move between the two agents while asleep, as both use Codex's own sessions. What it doesn't do yet is in [Codex facts](facts/codex.md#the-go-agent-codex-acp-gos-codexacp).

### Ante

Through Nushi's own bridge, `nushid ante-acp`, which runs an `ante serve --stdio` per session ([ADR 0030](adr/0030-our-own-bridge-for-ante.md)). Nothing to set up.

- It needs Ante 0.2.14 or newer: the `ante` on `PATH`, else `~/.ante/bin/ante`. The bridge follows 0.2.14 and was run on 0.3.2 and 0.4.1 too. 0.4 changed how Ante reports its MCP servers and words its errors, which Nushi reads from 0.59 on: with an older Nushi the MCP servers' check never ends on Ante 0.4, an error of Ante's shows empty, and `/compact` never ends (fixed in 0.60).
- It uses Ante's own settings, providers and sign-in (`~/.ante`, or `$ANTE_HOME`), so your default model until you pick another in the chat. A provider's key, such as `FIREWORKS_API_KEY`, comes from the environment.
- With more than one provider set up, the chat's model menu lists each one's models under its name, and picking a model of another provider moves the chat to it from the next message. A provider is listed when it needs no key, its key is in the environment, or you've stored a key or signed in for it (`ante auth add <provider>`, `ante auth login <provider>`); it shows when you next open a chat or pick a model. A provider you add to Ante's catalog shows after Nushi restarts. Needs Ante 0.3 or newer.
- An Ante chat resumes in a terminal with `ante --resume <session id>`.
- Ante leaves out a prompt's images when they don't fit what's left of the chat's context, and says nothing. So the bridge scales a big image down first (usually a JPEG of 1568 px at most), smaller as the chat fills. When even that won't fit, a note in the chat says so; `/compact` or a new chat makes room.

### oh-my-pi

Nushi runs your `omp --mode acp`. Nothing to set up once `omp` is on your login shell's `PATH`. Nushi was tried with 18.12.6.

- It uses omp's own config and keys: `~/.omp`, and the environment (`FIREWORKS_API_KEY` for Fireworks, whose models it then lists).
- To pick the model it starts on, set `modelRoles` in `~/.omp/agent/config.yml`:

  ```yaml
  modelRoles:
    default: fireworks/deepseek-v4.1-flash
  ```

- An omp chat resumes in a terminal with `omp --resume <session id>`. Nushi can't delete an omp session's history.

### OpenCode

Nushi runs your `opencode acp`. Nothing to set up once `opencode` is on your login shell's `PATH`. Nushi follows opencode 2.2.6 and needs 2.0.0 or newer: opencode 1 (npm's `opencode-ai`) isn't supported.

- It uses opencode's own config, providers and sign-in (`~/.config/opencode`, `~/.local/share/opencode`): sign in with `opencode auth login` in a terminal. Settings › Agents doesn't say whether you're signed in: opencode starts either way, with free models of its own.
- Model, effort and mode are opencode's. So are its permission prompts (`permissions` in its config): as installed it asks almost nothing, and its `plan` mode still runs shell commands.
- opencode loads a folder's config, plugins and MCP servers without asking, the folder's own and those of every folder above it. Nushi's trust card lists them before a chat starts there ([ADR 0031](adr/0031-warn-before-a-folder-runs-code-for-ante-and-omp.md)).
- **Only `/compact` is offered.** opencode 2.2.6 answers its other commands (`/init`, `/review`, `/goal`, your own) at once over ACP and then runs them where Nushi can't see, so the menu leaves them out. One typed by hand still goes out, and the next message waits behind it. If it needs a permission, opencode never asks, and the next message hangs until you press Stop. After the daemon restarts, the chat also shows what the command sent the model and what it answered.
- A subagent shows as a subagent row named by its description, with its steps under it and its last words as its result, running on after the turn as opencode 2.4 runs every subagent in the background. Nushi can't stop one or send it a message: nothing opencode offers a client does that.
- Background commands aren't listed, and they end when the chat goes to sleep ([ADR 0032](adr/0032-idle-chats-sleep.md)) or its agent stops.
- An opencode chat gets none of Nushi's tools (`show`, the previews, Jira's): [MCP servers and skills](mcp-and-skills.md).
- An opencode chat resumes in a terminal with `opencode --session <session id>`. Delete deletes its session, as opencode does. New chat's Sessions list also holds its subagents' sessions, which opencode doesn't mark.

### Pi

[Pi](https://pi.dev) runs through the same bridge as PiG, `nushid pi-acp`, which runs your `pi --mode rpc` per session ([ADR 0078](adr/0078-pi-and-pig-share-a-bridge.md)). Nothing to set up once `pi` is on your login shell's `PATH`. Nushi follows Pi 1.4.0 and needs 0.80.4 or newer; Settings › Agents then says Ready.

- It uses Pi's own settings, providers and keys in `~/.pi/agent` (or `$PI_CODING_AGENT_DIR`).
- **Pi has no permission prompts**: its tools run without asking.
- A folder's `.pi` settings, extensions and MCP servers load only once you've trusted the folder in Pi (`/trust` in a terminal `pi`).
- A Pi chat resumes in a terminal with `pi --session <session id>`. Delete moves its session file to the Trash, as Pi does.

### PiG

[PiG](https://pi-in-go.dev) runs through Nushi's own bridge, `nushid pig-acp`, which runs your `pig --mode rpc` per session ([ADR 0039](adr/0039-our-own-bridge-for-pig.md)). Nothing to set up once `pig` is on your login shell's `PATH`. Nushi follows PiG 0.8.0 and still runs 0.5.3; Settings › Agents then says Ready, with PiG's own version (from `pig version`, as 0.8.0's `pig --version` prints the Pi it ports).

- It uses PiG's own settings, providers and keys: `~/.pig` (or `$PIG_HOME`), and the environment (`FIREWORKS_API_KEY` for Fireworks).
- To pick what new chats start on, set it in `~/.pig/agent/settings.json`:

  ```json
  { "defaultProvider": "fireworks", "defaultModel": "accounts/fireworks/models/deepseek-v4p1-flash", "defaultThinkingLevel": "low" }
  ```

- **PiG has no permission prompts**: its tools run without asking.
- A folder's `.pig` settings, extensions and MCP servers load only once you've trusted the folder in PiG (`/trust` in a terminal `pig`).
- Settings › MCP servers lists and changes PiG's servers, yours and the folder's ([MCP servers and skills](mcp-and-skills.md)).
- A PiG chat resumes in a terminal with `pig --session <session id>`. Delete moves its session file to the Trash, as PiG does.

### Freehand

[Freehand](https://github.com/microsoft/FreeHand) runs through Nushi's thin wrapper `nushid freehand-acp` over your `freehand acp`. Nothing to set up once `freehand` is on your login shell's `PATH`. Nushi needs Freehand 0.1.3 or newer.

- It uses Freehand's own config and login in `~/.freehand` (or `$FREEHAND_HOME`): sign in with `freehand login` in a terminal.
- **Freehand has no permission prompts and no sandbox**: every command runs with your permissions without asking.
- Freehand has no project configuration. A folder's `AGENTS.md`, `CLAUDE.md` and project skills load only once you've trusted the folder in a terminal `freehand`.
- Model and reasoning effort come from Freehand's configured provider (`freehand models`, or the active connection's saved model list) and apply to the chat's session without changing your global Freehand config. Freehand doesn't list, fork or delete sessions over ACP, and a Freehand chat gets none of Nushi's tools ([MCP servers and skills](mcp-and-skills.md)).
- A Freehand chat resumes in a terminal with `freehand --resume <session id>`.

## Setting up adapters

Codex needs an adapter; Settings › Agents' **Set up** installs it.

- It needs Node and npm on the login shell's `PATH`; Nushi doesn't install them.
- It runs `npm ci` from Nushi's lockfile: every package's version and hash pinned, no install scripts, and no optional packages (such as the adapters' own Claude Code or Codex). npm's cache goes in the folder and is removed after.
- **Update** installs a newer adapter when Nushi pins one. **Remove** deletes it.
- `make adapters` writes the lockfiles again after a version changes ([Development](development.md)).

What each agent can do (fork, rewind, steering, questions, the context breakdown, MCP) follows what it reports. A control it lacks isn't shown.

## Sessions started elsewhere

New chat also opens a session started elsewhere, such as `claude` or `codex` in a terminal ([ADR 0035](adr/0035-open-sessions-started-elsewhere.md)).

- Press → (or "Sessions →" on the highlighted agent's row) to list the agent's sessions in the folder; from No folder, every folder's. Enter opens one as a chat.
- The agent replays it, and Nushi keeps its own copy of what shows from then on, as for every chat. It goes on in the same history the terminal resumes.
- A session still open elsewhere is marked. Claude and Ante let both write (Nushi asks first); Codex and oh-my-pi only one. Pi and PiG leave no mark, and both write. OpenCode leaves none either: it locks nothing.
