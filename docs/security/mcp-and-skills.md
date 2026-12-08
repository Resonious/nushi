# MCP servers, skills and plugins

Masking secrets in agents' MCP config, who may change servers, sign-in, and how skills and plugins are listed and written.

Back to the [security notes](../security.md): the trust model, the other pages and how to add an entry.

## MCP servers

### Masking secrets in MCP config

Claude's, Ante's and PiG's MCP configs hold secrets in clear. The daemon masks them before they leave it; a secret no rule recognizes still shows.

- **Reads:** Claude's config.
- **Reads:** Ante's `$ANTE_HOME/settings.json`.
- **Reads:** PiG's `mcp.json` in its agent folder, and a folder's own `.pig/mcp.json`.
- **Sends:** the server list to the Mac's app or a paired device, masked.
- **Limits:**
  - Env values are masked.
  - Header values are masked.
  - Secret-named flags and URL parts are masked.
  - An Authorization header's whole value is masked, whatever its scheme.
  - The password of a `-u`/`--user` user:password is masked, and one glued to `-p`.
  - `internal/secrets`' token shapes are masked anywhere in the command, its arguments or the URL.
  - PiG: an OAuth client's `clientSecret` is masked.
  - PiG: its `callbackUrl` and `authServerMetadataUrl` are masked as a server's URL.
  - Ante's and PiG's configs are masked the same way as Claude's.
- **Not covered:**
  - What none of those rules recognizes shows.
  - The value of a flag or variable whose whole name is only a count of tokens, a tokenizer or a key's path shows.
  - Examples of such names: `--max-tokens`, `--token-limit`, `TOKENIZER`, as `secrets.NotSecret` has them.
- **See:** [ADR 0021](../adr/0021-claude-config-is-the-mcp-source.md), [ADR 0058](../adr/0058-antes-mcp-servers-in-its-settings.md), [`internal/secrets`](../../internal/secrets/), [`internal/pigmcp`](../../internal/pigmcp/).

### Masking check results and sign-in errors

A server check, its error, or a failed sign-in can print a secret. These words go through the same mask before they leave the daemon, for every agent.

- **Sends:** what the check says of a server. For a failed one that is its detail; for PiG, the server's own stderr.
- **Sends:** the check's own error.
- **Sends:** a failed sign-in's or sign-out's words.
- **Limits:**
  - The values under secret keys of any JSON object in the text are masked.
  - The token shapes are masked anywhere.
  - The log's rule for values named like a secret is applied anywhere, whatever the name: `NAME=value`, `NAME: value`, `"key": "value"`.
  - So `keyPath=` and `max_tokens:` values are masked too.
  - In Python's exact `KeyError: 'NAME'`, only the name shows.
  - Then each word of each line is masked as an argument would be.
  - Each rule reads the text as printed. The log's rule runs as the log runs it.
  - The union of what the rules find is masked before the words are.
  - So the app is never sent what the log hides.
- **Not covered:**
  - A token split across lines shows.
  - A bare base64 blob shows.
  - JSON escaped inside a JSON string shows, such as `{\"password\": \"…\"}` in an error's body.
  - The JSON rule reads that as one string, and the name rule doesn't take it.
- **See:** [`internal/secrets`](../../internal/secrets/).

### Who may change MCP servers

A change writes an agent's config for a server it runs as you. So only the Mac's app may make one. This holds for every agent: Claude, Ante and PiG alike.

- **Limits:**
  - Adding, editing, removing and switching a server are `macOnly`: the Mac's app's alone.
  - Signing in and out are `macOnly` too. They open the Mac's browser.
  - Reason: the phone has no MCP page, and a change writes an agent's config for a server it runs as you.
  - Listing, with its check, stays open to a paired device.
- **See:** [`internal/api/api.go`](../../internal/api/api.go) (`macOnly`), [`internal/api/mcp.go`](../../internal/api/mcp.go).

### Claude: the health check

The check runs `claude mcp list` in the folder, which can start what the folder brings. So it runs only where the trust card finds nothing untrusted.

- **Runs:** `claude mcp list` in the folder.
- **Limits:**
  - It runs outside `--bare`, since it lists plugins' and claude.ai's servers.
  - It runs only when the trust card's check finds nothing untrusted there for Claude.
  - Otherwise, or when that check fails, the servers come unchecked with the reason.
  - That holds whichever client asks: the Settings page for a folder another agent's card passed, or a paired phone.
- **See:** [ADR 0021](../adr/0021-claude-config-is-the-mcp-source.md), [`internal/claudemcp`](../../internal/claudemcp/).

### PiG: the health check

The check runs `pig mcp list --json`, which starts servers. In a folder PiG doesn't trust it runs in an empty folder, so it starts nothing that folder brings.

- **Runs:** `pig mcp list --json`, two minutes at most, as the chats' `pig` with their environment.
- **Runs:** opening the page runs it.
- **Writes:** PiG may create its own `<agent dir>/mcp-auth.json` (`{}`, 0600) when an HTTP server is listed. That is PiG's write, in its own folder.
- **Limits:**
  - In a folder PiG trusts, by `trust.json` as Nushi reads it, the check runs in the folder.
  - There it loads no extensions, reads the project's file and starts every enabled server. So it starts only what a PiG chat there would.
  - In a folder PiG doesn't trust, it runs in an empty temporary folder, removed after.
  - So a list asked for any folder starts nothing a folder brings and reads nothing of it, whatever the pig's version.
  - Settings names one folder; a paired device may name any.
  - It isn't gated by the trust card, which shows nothing for PiG.
  - A failed server's `error` is the server's own stderr. PiG keeps about 3 KB of it. It is shown masked, as above.
  - What pig prints is read through a 4 MB limit, stdout and stderr each.
  - Past the limit, the error says "pig printed more than 4 MB", never a fragment.
- **See:** [ADR 0078](../adr/0078-pi-and-pig-share-a-bridge.md), [`internal/pigmcp`](../../internal/pigmcp/).

### Ante's MCP servers

Ante's settings hold secrets in clear too, masked the same way. Nushi writes Ante's server list and runs Ante's check and sign-in, so the Mac's app can add a server Ante runs as you.

- **Writes:** only `mcp_servers` of `$ANTE_HOME/settings.json`, under Ante's flock, atomically, keeping its mode.
- **Runs:** Check runs `ante serve` in an empty temp folder. That starts every server in your settings.
- **Runs:** Log in runs `ante auth login`, or `ante mcp login --force` on Ante 0.2.15, as you, in `$ANTE_HOME`.
- **Runs:** Nushi first asks `ante <group> login --help` which of the two it is.
- **Runs:** the API's Logout runs `ante auth logout`, with the same check as Log in.
- **Limits:**
  - A settings file that isn't JSON is refused.
  - The check isn't gated by the trust card, since it runs in an empty temp folder.
  - Log in runs under `/usr/bin/script`, as Claude's does.
  - The server name is checked and passed after `--`.
  - Only a name in your `mcp_servers` is accepted, because the command also signs in to providers.
  - Ante opens the browser, listens on a local port and keeps the token in its own files. Nushi never reads them.
  - Only the Mac's app can start a sign-in, as for Claude's.
- **See:** [ADR 0058](../adr/0058-antes-mcp-servers-in-its-settings.md), [`internal/antemcp`](../../internal/antemcp/).

### Claude: adding, removing and signing in

Nushi runs Claude's own MCP commands, so the Mac's app can add a server Claude runs as you, as a prompt could.

- **Runs:** `claude mcp add-json/remove/login/logout`.
- **Limits:**
  - Names are checked and passed after `--`.
  - `login` runs under `/usr/bin/script`, given the path Go's lookup found.
  - So a relative `PATH` entry such as `node_modules/.bin` never runs a folder's own `claude`.
  - On Linux, util-linux's `script -c` takes the command as a shell's line.
  - There each word is single-quoted and run by `/bin/sh`, with `SHELL` set to it.
  - So a name can't split or expand into another command.
- **See:** [ADR 0021](../adr/0021-claude-config-is-the-mcp-source.md), [`internal/claudemcp`](../../internal/claudemcp/).

### PiG: signing in and out

Sign-in opens the browser and stores a token. Only the Mac's app can start it.

- **Runs:** Log in runs `pig mcp login --timeout 300 -- <name>` in the folder.
- **Runs:** Logout runs `pig mcp logout -- <name>`.
- **Limits:**
  - No terminal is used. PiG opens the browser with `open` and listens on a local port.
  - PiG keeps the token in its `mcp-auth.json`. Nushi never reads it.
  - Only the Mac's app can start it, as for Claude's.
- **See:** [`internal/pigmcp`](../../internal/pigmcp/).

### Claude: the on/off switch

The switch changes which servers Claude starts in a folder. It writes as little as it can, and lets Claude write its own `~/.claude.json`.

- **Writes:** only the two MCP lists of the project's `.claude/settings.local.json`, atomically, keeping its mode.
- **Writes:** it may add that file to `.git/info/exclude`.
- **Runs:** a user or local server's switch runs `claude -p --bare` in the folder, with two control requests on stdin. The name goes as JSON.
- **Limits:**
  - For a user or local server, Claude writes `~/.claude.json` itself.
  - `--bare` runs none of the folder's hooks, helpers or servers.
  - `.claude/settings.local.json` refuses any link on the way to it.
  - That sets it apart from other `jsonsettings.EditIn` writes, which follow a link that stays in the folder.
- **See:** [ADR 0021](../adr/0021-claude-config-is-the-mcp-source.md), [`internal/claudemcp`](../../internal/claudemcp/).

### PiG: writing server config

Nushi writes PiG's server files, so the Mac's app can add a server PiG runs as you. A project server reaches everyone who trusts that repository in PiG.

- **Writes:** PiG's `mcp.json` in its agent folder, or a folder's own `.pig/mcp.json`.
- **Writes:** only on the user's action in Settings, one key of `mcpServers` at a time, through `internal/jsonsettings`.
- **Limits:**
  - Your file is written through a link, as PiG follows one.
  - The project's file is written only inside the folder, through an `os.Root`.
  - So a repository's `.pig` that is a link can't lead the write elsewhere.
  - A link on the way to `.pig/mcp.json` is followed as the system follows it. That covers the file, or a folder such as `.pig`.
  - Its folders are resolved for real before its target is joined, so Nushi writes the file PiG would.
  - A link that stays in the folder is followed: its target is replaced with the target's mode, and the link kept.
  - A link that leads out or to nothing is refused in plain words.
  - No folder is made for a link.
  - These link rules hold for every `jsonsettings.EditIn` write.
  - The exception is Claude's `.claude/settings.local.json`: it still refuses any link on the way to it.
  - A change that leaves the servers as they were writes nothing: no file, no folder, no added key.
  - Nushi never writes PiG's `trust.json`. It only reads it, to mark a project's servers PiG won't load.
- **See:** [ADR 0021](../adr/0021-claude-config-is-the-mcp-source.md), [ADR 0078](../adr/0078-pi-and-pig-share-a-bridge.md), [`internal/pigmcp`](../../internal/pigmcp/), [`internal/jsonsettings`](../../internal/jsonsettings/).

### PiG: the on/off switch

The switch writes `enabled` in the file that has the server. A switch on one of your servers needs no trust and touches no repository.

- **Writes:** for a project server, `enabled` in the project's file.
- **Writes:** for one of yours, `enabled` in your own `mcp.json`. That turns it on or off everywhere, as PiG's own flag means.
- **Limits:**
  - Nushi writes no override entries. It reads them.
  - Where a trusted folder's file overrides one of yours, its switch is refused with why: "Set by this folder's .pig/mcp.json".
- **See:** [`internal/pigmcp`](../../internal/pigmcp/).

### JSON settings writes

`internal/jsonsettings` writes every agent's JSON settings: Claude's, Ante's, Pi's and PiG's, MCP's too. It changes only what it must, and refuses a file it can't write safely.

- **Writes:** only the changed keys' values, into the file's text. Every other byte is kept.
- **Writes:** atomically, keeping the file's mode.
- **Limits:**
  - The decoded result is checked. Otherwise the write is refused, naming the file, and the file is left as it was.
  - A file that isn't JSON is refused.
  - A file without its owner's write bit, through a link or not, is refused as `<file> is read-only: Nushi leaves it as it is`. PiG fails there too.
  - A link to nothing is refused in plain words.
  - A loop of links is refused in plain words.
  - A folder Nushi can't write in is refused in plain words.
  - That folder refusal is because Nushi writes the new file beside the old one, where PiG writes in place.
- **See:** [`internal/jsonsettings`](../../internal/jsonsettings/).

## Skills and plugins

### Skill and plugin text

Skills' and plugins' text is its authors'. A plugin's text is a third party's. It could carry hidden characters, links or instructions.

- **Limits:**
  - Shown as plain text, with control and bidi characters dropped.
  - Never shown as Markdown or links.
  - Never sent to an agent.
  - Skill folders whose names have control or invisible characters are skipped.
  - No agent runs to list skills.
- **See:** [ADR 0051](../adr/0051-the-skills-manager.md), [`internal/skillfile`](../../internal/skillfile/).

### Paths the app sends for Delete and Link

The app sends a path for Delete and Link. Each call checks the path itself, whatever the app sends.

- **Limits:**
  - A path must be a skill Nushi listed, right in a listed root.
  - The list says of each skill whether its path is one file: `one_file`.
  - It says whether Delete would refuse it: `no_trash`.
  - It says whether Link for the listing's agent would refuse it: `no_link`.
  - Those flags come from the checks the calls themselves refuse by: `skillfile.CanTrash` in each reader's own places, opencode's `Refuse`, Claude's `CanLink`.
  - So the app offers neither action there, and reads nothing from a path's shape.
  - The calls still check on their own.
  - A project's linked roots are never listed.
- **See:** [ADR 0051](../adr/0051-the-skills-manager.md), [`internal/skillfile`](../../internal/skillfile/), [`internal/opencodeskills`](../../internal/opencodeskills/), [`internal/claudeskills`](../../internal/claudeskills/).

### Deleting and opening a skill

Delete moves a skill folder to the Trash. It only acts on a real skill folder in a skills root, so it can't trash something else.

- **Runs:** `/usr/bin/trash`. On Linux, `gio trash` from `PATH`; without it, Delete is refused naming gio.
- **Runs:** Open uses `open -t`: as text, whatever the file is.
- **Limits:**
  - The folder must sit right in your skills folder, or in a project's `.claude/skills`.
  - A project's `.claude/skills` must not be a link, nor its `.claude`.
  - The folder must hold a `SKILL.md`.
  - A shared skill goes to the Trash only when it and every link to it can. Nothing is moved before that is known.
  - A skill folder that is a link is listed as one, and Delete moves the link.
- **See:** [ADR 0051](../adr/0051-the-skills-manager.md), [`internal/skillfile`](../../internal/skillfile/).

### Link for Claude

Link makes a shared skill some agent lists visible to Claude. It writes a link into `.claude/skills`, so it must not replace anything or write through a linked `.claude`.

- **Writes:** a relative symlink in `.claude/skills`.
- **Limits:**
  - Never through a linked `.claude`.
  - Nothing is replaced.
  - Only to a shared skill some agent lists.
- **See:** [ADR 0052](../adr/0052-skills-for-every-agent-and-the-shared-folder.md), [`internal/claudeskills`](../../internal/claudeskills/).

### Project folders

An agent could swap a folder for a link between Nushi's check and its act. Project writes go through an `os.Root`, so that can't lead outside.

- **Limits:**
  - A project's skill is trashed, linked and its settings written through an `os.Root` of its repository.
  - Claude's skills and MCP servers run no git in the folder.
  - The repository's top and the project are read from its files, as the trust card does: `skillfile.Top`, `git.TrustRoot`.
  - `git.TrustRoot`'s one `git config --file` only reads the main checkout's config file.
- **See:** [`internal/skillfile`](../../internal/skillfile/), [`internal/git/checkout.go`](../../internal/git/checkout.go).

### Claude's skill and plugin settings

Nushi changes Claude's skill and plugin switches and runs `claude plugin`. Each write is one key.

- **Runs:** `claude plugin`, only in Claude's config folder. Ids are checked and passed after `--`.
- **Writes:** one key each: `skillOverrides`, `disableBundledSkills`, `enabledPlugins`.
- **Writes:** in your `settings.json`, or the project's local settings.
- **Limits:**
  - In your `settings.json`, a link is followed.
  - In the project's local settings, links are refused.
  - The file is replaced at once, with every other byte kept, by `jsonsettings`.
- **See:** [ADR 0051](../adr/0051-the-skills-manager.md), [`internal/claudeskills`](../../internal/claudeskills/), [`internal/jsonsettings`](../../internal/jsonsettings/).

### Other agents' skill switches

Other agents' settings are written only on a switch, one list each. A write that can't keep the rest of the file is refused.

- **Writes:** one list per agent:

  | Agent | List | File |
  |---|---|---|
  | Codex | `[[skills.config]]` path entries | `config.toml` |
  | Pi | `skills` | yours, or the folder's `.pi/settings.json` |
  | PiG | `skills` | yours, or the folder's `.pig/settings.json` |
  | Ante | `exclude_skills` | its settings |
  | omp | `disabledExtensions` | its config |
  | opencode | `policies`: one `skill.use` deny entry | your global `opencode.json`, or an `opencode.jsonc` there without one |

- **Limits:**
  - Links in a project are refused; yours are followed.
  - Codex: written as text. The decoded result is checked to be the original with only that change.
  - Pi and PiG: in the folder's file, entries are relative: `-skills/<folder>`.
  - Pi and PiG: every other byte is kept, else refused.
  - Pi and PiG: a linked `.pi` or `.pig` is refused.
  - omp: written only in a file yaml.v3 writes back unchanged.
  - opencode: the entry names the skill's id. It is put into or cut out of the file's text.
  - opencode: every other byte and every comment is kept.
  - opencode: the decoded result is checked to be the original with only that change.
  - opencode: otherwise refused, naming the file and the entry to add by hand.
  - opencode: a file that doesn't read is never written.
- **See:** [ADR 0052](../adr/0052-skills-for-every-agent-and-the-shared-folder.md), [`internal/codexskills`](../../internal/codexskills/), [`internal/piskills`](../../internal/piskills/), [`internal/anteskills`](../../internal/anteskills/), [`internal/ompskills`](../../internal/ompskills/), [`internal/opencodeskills`](../../internal/opencodeskills/).

### New settings files

A settings file of yours that Nushi makes is private to you. One that exists keeps its mode.

- **Writes:** these files, when Nushi makes them:

  ```
  Claude's, Ante's, Pi's or PiG's settings.json
  Codex's config.toml
  omp's config.yml
  opencode's opencode.json
  ```

- **Limits:**
  - A new file is 0600, in a 0700 folder if that's new too (`atomicfile.Rewrite`).
  - A file that exists keeps its mode.
  - A project's local settings stay 0644, as git would make them.
- **See:** [`internal/atomicfile`](../../internal/atomicfile/).

### opencode's skill places

Nushi reads opencode's skill places as opencode reads them, so the list matches what opencode loads.

- **Reads:** these places, from the folder up to `/`, and yours:

  ```
  .opencode/skills
  .agents/skills
  .claude/skills
  ```

- **Reads:** its switch only from the policies of your global `opencode.json` and `opencode.jsonc`.
- **Limits:**
  - Groups of skills are read six folders deep.
  - Links inside a place are followed, but not a linked group in a project's place.
  - At most 2000 folders a place.
  - A place that itself holds a `SKILL.md` is one skill to opencode. It is listed as that file, never as a folder.
  - That holds also when it is found a second way: through a linked group of yours that leads to the folder it is in.
  - So Delete and Link refuse it.
  - And the place, with every skill in it, can't go to the Trash.
- **See:** [ADR 0052](../adr/0052-skills-for-every-agent-and-the-shared-folder.md), [`internal/opencodeskills`](../../internal/opencodeskills/).
