# Trust cards and what a folder brings

What a folder's config loads into each agent without asking, and the trust card that shows it first.

Entries run from the most exposed to the least.

Back to the [security notes](../security.md): the trust model, the other pages and how to add an entry.

### opencode: what a folder loads

opencode asks nothing and keeps no trust record. Opening a folder runs that folder's code inside opencode at once.

- **Runs:** opening a folder imports its plugins into opencode's own process.
- **Runs:** opening a folder starts its local MCP servers at once.
- **Runs:** its agents may use every tool unless a rule says otherwise.
- **Runs:** Nushi's listing of the agents runs `opencode --version`.
- **Writes:** `opencode --version` makes opencode's folders in your home if they aren't there.
- **Not covered:** Nushi's card is the only warning.
- **See:** [ADR 0031](../adr/0031-warn-before-a-folder-runs-code-for-ante-and-omp.md) and its amendment, [`internal/opencodetrust`](../../internal/opencodetrust).

### opencode trust card: what it shows

The card shows each file whole before opencode starts in a folder. It follows opencode's own walk, so it looks past the repository's root.

- **Reads:** the chat's folder and every folder above it, up to `/`.
- **Reads:** in each of those folders, the files and folders below.

```
opencode.json
opencode.jsonc
.opencode/opencode.json
.opencode/opencode.jsonc
.opencode/  plugins, tools, agents, modes, commands, skills
.claude/skills
.agents/skills
```

- **Limits:** the home folder's own config is left out.
- **Limits:** opencode's config folder is left out.
- **Limits:** `AGENTS.md` is left out.
- **See:** [ADR 0031](../adr/0031-warn-before-a-folder-runs-code-for-ante-and-omp.md), [`internal/opencodetrust`](../../internal/opencodetrust).

### opencode trust card: the summary above a config

Above each config, the card spells out what that config makes opencode do. It shows these:

- What the config imports, starts, runs and allows without asking.
- The package a model provider imports into opencode. opencode installs it from npm if it is missing.
- Where it sends that provider's requests. Your key for that provider goes with them.
- The environment variables it takes that key from. Names only.
- The headers it adds. Names only.
- The references it has opencode clone or read.
- The files (`{file:…}`) it copies into its settings. Named, never read.
- The environment variables (`{env:…}`) it copies into its settings. Names only.
- **See:** [`internal/opencodetrust`](../../internal/opencodetrust).

### opencode trust card: links

A link could swap in a file the card never showed. So Nushi reads nothing through a link, and most links ask every time.

- **Reads:** regular files only. Nushi only reads, it never writes.
- **Reads:** nothing through a link.
- **Limits:** a linked file or folder shows as a link and asks every time.
- **Limits:** one exception: a link that leads to one of the places the card shows, or into one.
- **Limits:** there, what it leads to is shown and hashed as itself.
- **Limits:** an example: a skill in `.claude/skills` linked to the one in `.agents/skills`, as Link for Claude… makes it.
- **Limits:** such a link is remembered by its text and the path it resolves to.
- **Limits:** a remembered link that later leads elsewhere asks again.
- **Limits:** only a link in a skills place that leads into one is remembered.
- **Limits:** any other link asks every time, wherever it leads. Examples: an `opencode.json`, `.opencode` itself, anything in its plugin, agent or command folders.
- **Limits:** the reason: opencode would load what such a link leads to as more than the skill's file the card shows.
- **Reads:** to know where a link leads, Nushi resolves it. That looks at each name on its way, wherever that is.
- **Limits:** resolving a link opens no file.
- **See:** [`internal/opencodetrust`](../../internal/opencodetrust).

### opencode trust card: what it names but does not read

Some things a config points at live outside the places the card reads. The card names them and stops there.

- **Reads:** nothing outside those places. Examples: a plugin's path, a server's script, a `{file:…}`.
- **Not covered:** a change to such a named file doesn't ask again.
- **Reads:** one exception: a plugin's path inside the config's own folder is looked at.
- **Limits:** that look is a stat through an `os.Root`. Nothing outside the folder is reached, and nothing is opened.
- **Limits:** a file at that path is one opencode refuses. The card says it isn't imported while it is a file.
- **Limits:** a folder in its place would be imported.
- **See:** [`internal/opencodetrust`](../../internal/opencodetrust).

### Pi and PiG

**Pi and PiG run every tool call without asking.** A folder's own settings load only once you trust the folder in that agent.

- **Runs:** every tool call, without asking.
- **Reads:** a folder's `.pi` or `.pig` only once trusted in that agent.
- **Reads:** `AGENTS.md` and `CLAUDE.md` regardless of trust.
- **Limits:** the bridge refuses a Pi older than its `Min`. That `Min` is the version that has the trust gate.
- **Writes:** the bridge trashes a session's file only for an id whose header it found.
- **See:** [ADR 0039](../adr/0039-our-own-bridge-for-pig.md), [ADR 0078](../adr/0078-pi-and-pig-share-a-bridge.md).

### Reading PiG's version

The bridge and the Agents page run PiG to read its version. The bare run is shaped so a pig that took the word for a prompt can do no harm.

- **Runs:** `pig --version`.
- **Runs:** `pig version`, only when `pig --version` prints a Pi of 1.6.0 or later. That is PiG 0.8.0's form.
- **Limits:** both commands were seen to write nothing.
- **Limits:** 10 s each at most.
- **Limits:** stdin empty.
- **Limits:** `pig version` runs bare. Its environment is only the variables below.

```
PATH
HOME
PIG_HOME
PIG_CODING_AGENT_DIR
```

- **Limits:** `HOME`, `PIG_HOME` and `PIG_CODING_AGENT_DIR` are each an empty temp folder.
- **Limits:** those temp folders are removed after.
- **Limits:** no other variable is set.
- **Limits:** its working folder is that temp `HOME`.
- **Limits:** so it finds no key to call a model with.
- **Limits:** it finds none of your settings or sessions to write to.
- **Limits:** it finds no `AGENTS.md` or folder of yours to read or name.
- **See:** [ADR 0039](../adr/0039-our-own-bridge-for-pig.md), [ADR 0078](../adr/0078-pi-and-pig-share-a-bridge.md). Stdin empty since 2026-11-26.

### Freehand

**Freehand has no sandbox and no permission prompts.** Every command its `bash` tool runs executes with your permissions, without asking. A folder brings it nothing until you trust the folder in a terminal `freehand`.

- **Runs:** every `bash` command, without asking.
- **Reads:** Freehand loads no project configuration, hooks or project MCP servers.
- **Reads:** `AGENTS.md`, `CLAUDE.md` and project skills only once the folder is trusted in a terminal `freehand`.
- **Limits:** `freehand acp` never trusts a folder on its own, so Nushi's trust card for it is empty.
- **Reads:** Nushi lists skills in `$FREEHAND_HOME/skills`, `.freehand/skills` and `.agents/skills`, never following a linked project root.
- **Reads:** `projects` in `$FREEHAND_HOME/config.json`, to know whether a folder is trusted.
- **See:** [`internal/freehand`](../../internal/freehand), [`internal/freehandskills`](../../internal/freehandskills), [Freehand facts](../facts/freehand.md).

### omp

omp loads a project's code without asking. A project's debug adapter config can make it launch a program.

- **Runs:** a project's extensions, hooks, tools, command modules and LSP servers, without asking.
- **Runs:** the program a project's debug adapter config names, once its `debug` command is allowed.
- **Runs:** the `debug` command runs through bash.
- **Reads:** debug adapter configs: `dap.json` and its `.yaml`, `.yml` and dot-named forms.
- **Limits:** the card shows each of these whole.
- **Limits:** omp's bash asks first.
- **Not covered:** omp's writes don't ask.
- **See:** [ADR 0031](../adr/0031-warn-before-a-folder-runs-code-for-ante-and-omp.md), debug adapter configs on the card since 2026-12-02. [`internal/omptrust`](../../internal/omptrust).

### Codex

Nushi's Go agent tells Codex to trust every session's cwd. So a folder's config and rules load without asking.

- **Runs:** a folder's `.codex/config.toml` loads without asking: MCP servers, commands' environment, sandbox, plugins.
- **Runs:** a folder's rules load without asking.
- **Reads:** Codex's trust record. Nushi only reads it, never writes it.
- **Limits:** the card is keyed by a hash of every file shown.
- **Limits:** the hash is checked again on "Start anyway".
- **Limits:** links aren't followed.
- **Writes:** Codex snapshots each thread's shell environment, secrets included, into `$CODEX_HOME/shell_snapshots/<thread>.sh` (0644).
- **Not covered:** Nushi's card is the only warning.
- **See:** [ADR 0029](../adr/0029-warn-before-a-folder-runs-code-for-codex.md); codex-acp did the same. [`internal/codextrust`](../../internal/codextrust).

### Claude trust card

The card warns before Claude starts in a folder. It fails closed in the three cases listed below.

- **Reads:** `~/.claude.json`. Never writes it.
- **Writes:** "Start anyway" goes to `trusted.json`.
- **Limits:** trust of the home folder or `/` covers that folder only.
- **Limits:** `~/.claude` is never the home folder's own.
- **Limits:** it lists any string setting named like Claude's credential helpers: `…Helper`, `…AuthRefresh`, `…CredentialExport`.
- **Limits:** it lists a skill's raw front matter when it has hooks.
- **Limits:** it lists a `.mcp.json` it can't read.
- **Limits:** a chat on a pull request is checked again in its new worktree before the agent starts.
- **Limits:** a fork's head counts no earlier trust.
- **Limits:** on a fork's head, "Start anyway" holds only for the commit the card showed.
- **See:** [ADR 0023](../adr/0023-warn-before-a-folder-runs-code.md) and its amendment, [`internal/claudetrust`](../../internal/claudetrust).

### Ante bridge

The bridge runs `ante serve --stdio` under `nushid ante-acp`. It reads only the four things below, never a credential's value.

- **Runs:** `ante catalog`.
- **Runs:** `ante auth list --json`.
- **Reads:** from `ante auth list --json`, the names of the credentials Ante has stored and the providers that use them. Never a value.
- **Reads:** from `ante auth list --json`, which of a provider's key variables are set.
- **Limits:** these list the providers a chat can move to.
- **Limits:** both commands run again when a session opens, an option is set or a prompt comes.
- **Limits:** at most once every 5 s.
- **Limits:** `ante catalog`'s warnings are matched, never kept or logged. They can quote `catalog.json`.
- **Reads:** sessions' `meta.json`.
- **Reads:** a subagent's event log, at most 64 MB, a regular file.
- **Reads:** nothing else.
- **Limits:** the log is read only for an id of Ante's form.
- **Limits:** for a cancelled call, only the session's own subagents' logs.
- **Limits:** the log is shown as any tool call's output.
- **Writes:** removes a session's folder only for an id of Ante's form.
- **See:** [ADR 0151](../adr/0151-antes-other-providers-in-its-model-menu.md), [ADR 0031](../adr/0031-warn-before-a-folder-runs-code-for-ante-and-omp.md).

### Ante prompt images

Images in a prompt are written to disk for Ante. A big one is decoded and scaled down first.

- **Writes:** prompt images go to a private temp folder, removed when the bridge ends.
- **Limits:** decoding uses `internal/imagefit`: PNG, JPEG, GIF and WebP with Go's own decoders.
- **Limits:** none past 36 megapixels, judged by its header.
- **Limits:** 36 megapixels is 144 MB of 8-bit RGBA, twice that for a 16-bit PNG.
- **Limits:** one it can't decode goes as it is.
- **See:** [`internal/imagefit`](../../internal/imagefit).

### Old text of a write

To show a write's diff, the Ante and Pi bridges read the file's old text.

- **Reads:** a write's old text from a regular file of at most 1 MB.
- **Limits:** no links.
- **See:** [`internal/toolcall`](../../internal/toolcall).
