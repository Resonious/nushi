# Agents and how they run

Agents run as you with your shell's environment; the Go ACP agents for Claude and Codex, sign-in, stopping, and what agents send.

Back to the [security notes](../security.md): the trust model, the other pages and how to add an entry.

## Starting agents

### Agents run as you

Nushi runs your own agent CLIs as you, with your login shell's environment, secrets included. Whatever an agent does, it does with your rights and your secrets.

- **Reads:**
  - Your CLIs, from the login shell's `PATH`.
  - The login shell's environment, secrets included.
  - The daemon reads it once as it starts, before it serves.
- **Runs:**
  - Your shell, once, as `-l -i -c`, so its config runs.
  - Until a reading has worked, also `-l -c` the same way alongside it. That one stands in when the first fails.
  - Finding agents runs `--version`, and `claude auth status`, as you, as a chat would.
- **Writes:**
  - Nothing to your shell's config or variables.
  - The daemon applies the environment to its own, as a terminal would. Variables are set, and one your profile or rc unsets is unset.
  - So what the daemon runs itself gets that environment too.
  - On Mac and Linux it also applies the shell's `umask` and soft open-files limit. The agents inherit them.
- **Sends:**
  - The values stay in the daemon's memory and the agents' processes.
  - The log gets names only, at DEBUG.
  - The API carries the shell, when the reading ended, and why it failed.
  - `NUSHI_*` and `NUSHID_*` variables never reach an agent. A chat's tools key is among them.
  - A chat's folder reaches the agent only as `cwd`.
- **Limits:**
  - Reading the shell: 5 s, then it is killed with what it started.
  - Finding agents: 10 s at most.
- **See:** [ADR 0037](../adr/0037-agents-you-set-up.md), [ADR 0048](../adr/0048-agents-start-with-the-login-shells-environment.md).

### Claude's task tools

Claude's agent gets `CLAUDE_CODE_ENABLE_TODO_TOOLS=1` unless your environment sets it. This gives the model Claude Code's task tools.

- **Writes:** the session's to-do list, as files in Claude's config folder (`tasks/`).
- **Runs:** nothing.

### No agent installed by Nushi

Nushi installs no agent. The Node adapters it once set up with `npm ci` are gone.

- **Writes:** nothing to `<data>/agents`, the folder the adapters were set up in. It is left as it is until the v0.67.0 release.
- **Runs:** nothing from `<data>/agents`.
- The folder stays so that going back from a beta to v0.66.0 still finds codex-acp ([ADR 0108](../adr/0108-beta-versions.md)).
- **See:** [ADR 0066](../adr/0066-claude-through-nushis-go-agent.md) for Claude's adapter, used until 2026-11-04. [ADR 0142](../adr/0142-codex-through-nushis-go-agent.md) for Codex's, used until 2026-12-07.

## What agents send

### Messages from an agent

An agent's ACP messages are input Nushi doesn't control. A bad one must not crash the daemon or stall the connection.

- **Limits:**
  - A panic while handling one becomes a JSON-RPC error.
  - A malformed form is refused.
  - A message over 256 MB is read to its end and skipped, and the connection goes on (`agentproc.MaxRead`).
  - acp-go answers such a request with an error, fails the call such a response answers, and drops and logs such a notification.
  - The bridges end a CLI that sends a line that long.
  - A message missing a property the ACP schema requires, at any depth, is refused the same way (acp-go v0.4.0).
  - So a request is answered Invalid params, a response becomes its call's error, and a notification is dropped and logged.
  - A request to the API over 32 MB unzipped is refused before it is decoded (`api.MaxRequest`).

### Images and links in an agent's Markdown

An agent's Markdown could point at any local file or any web address. Nushi limits what it loads and opens.

- **Reads:**
  - Local images only from regular files of 20 MB at most.
  - In a preview's Markdown, only the chat's files, through `WatchChatFile`.
- **Sends:**
  - Remote images are fetched only after a click.
  - In a preview's Markdown, remote images show as text.
- **Limits:**
  - Links open http(s) only.
  - An HTML `<img>` in Markdown is the same image as `![]()` would be, through the same builder.
  - Only its `src`, `alt`, `width` and `height` are read. So it fetches nothing `![]()` doesn't.
  - The rest of the HTML stays text.

### SVG images

An SVG is a document that can hold scripts, links and other files. Nushi draws one only after a strict check.

This covers a local `.svg`, one through `WatchChatFile` whose bytes start as one, and a `data:image/svg+xml` URL.

- **Runs:** `flutter_svg` draws it. It runs no script.
- **Limits:** `svg_image.dart`'s `svgRefusal` must pass it first:
  - 1 MB at most.
  - 20,000 elements at most.
  - Well-formed UTF-8 XML with an `svg` root.
  - No DOCTYPE, so no entities.
  - No processing instruction but the XML declaration.
  - No element outside SVG's namespace.
  - None of these elements, media and animation included:
    ```
    script  foreignObject  iframe  object  embed  canvas
    media elements
    animate…  set  discard
    ```
  - No event handler attribute (`on…`).
  - No `href`, `xlink:href`, `src` or `xml:base` but `#id`. So no other file, no `data:` image inside it, and no link.
  - No `url(…)` but `url(#id)` in a style sheet or an attribute.
  - No `@import` or CSS escape in a style sheet or an attribute.
  - A refused SVG shows as its alt text and why.
  - A remote SVG behind "Load image" isn't drawn. Flutter's decoders take none.
- **See:** `app/lib/images/svg_image.dart`, issue #69.

### Background shells' output

The daemon shows a background shell's output by reading its output file.

- **Reads:** only a regular `<task id>.output` in a `tasks` folder, no link, its last 64 KB.

### Finding a chat's session gone

Nushi checks whether the agent still has a chat's session. It only reads, and it never deletes the chat for it.

- **Reads:** only Claude's project folder for the chat's folder. It opens it and `lstat`s `<id>.jsonl`.
- **Writes:** nothing, and it removes nothing. The chat is marked and kept, with its record, worktrees and scratch folder as they are.
- **Limits:** ids with `/` or a leading `.` are refused.
- **See:** [ADR 0015](../adr/0015-delete-takes-the-agents-history.md) and its amendment of 2026-11-25.

### Listing sessions started elsewhere

Nushi lists agent sessions you started outside it. It only reads.

- **Reads:**

  | Agent | What is read |
  | --- | --- |
  | Claude | `sessions/*.json`, and transcripts' first records |
  | Codex | rollouts and lock files |
  | omp | headers, and locks via F_GETLK |
  | omp, on Linux also | `/proc/locks`, and the `/proc/<pid>/fd` links of a lock's holder, to tell its file on btrfs |
  | Ante | `meta.json`, and `lsof` on its `events.jsonl` |
  | Ante, on Linux | the `/proc/<pid>/fd` links of your processes, instead of `lsof` |

- **See:** [ADR 0035](../adr/0035-open-sessions-started-elsewhere.md).

## Claude's Go agent

### Claude's ACP agent and its process

The daemon runs Nushi's own Go agent, `claudeacp`, for every Claude chat. It runs your `claude` with your environment, so a mistake here runs as you.

- **Reads:** no credentials itself.
- **Runs:**
  - Itself as the agent: `nushid claude-acp`, through `os.Executable`, in the data folder.
  - With the chat's environment, the login shell's ([ADR 0048](../adr/0048-agents-start-with-the-login-shells-environment.md)).
  - With `CLAUDE_CODE_EXECUTABLE` naming the `claude` found on `PATH`.
  - The user's `claude` once per session, in the session's folder.
  - It passes `--allow-dangerously-skip-permissions`, so the client may switch to bypass later. Claude's own settings can still forbid it.
- **Sends:** to `claude`:
  - the agent's environment plus `_meta.claudeCode.options.env`
  - the client's MCP servers, through a file (see below)
  - settings; a JSON `settings` still goes on the command line
- **Sends:** its stderr, claude's included, to the log through the agents' redaction, at INFO.
- **Limits:**
  - The session's folder must be absolute and a folder, else it is refused.
  - No `--allow-dangerously-skip-permissions` as root without `IS_SANDBOX`.
  - The log takes a session's stderr at most 20 lines at once, then 2 a second.
  - Each line is cut at 1 KiB, and the rest counted.
  - It logs no prompt or text.
- `settings.json`'s old `claudeGoAgent` is ignored.
- **See:** [ADR 0066](../adr/0066-claude-through-nushis-go-agent.md).

### Claude's MCP servers

Stdio MCP servers are commands claude runs as you, as with claude-agent-acp. Their env values and headers can hold tokens.

- **Writes:** the client's MCP servers to a 0600 file, in a 0700 temp folder of its own. `--mcp-config` names it.
- The file is removed once claude has answered initialize.
- This keeps env values and headers, tokens included, off claude's command line. There `ps` would show them to any local user.
- **See:** claude-acp-go v0.4.0, which brought the file.

### Stopping claude

The daemon stops claude by killing the agent's process group. What is outside that group outlives the kill.

- **Runs:** every claude in the agent's own process group.
- The daemon kills that group when an agent overstays `stopGrace`. This ends every claude, its stdio MCP servers and its hooks.
- SIGTERM closes the sessions as stdin's end does.
- **Not covered:** claude's Bash commands, background ones included. Each leads a group of its own, out of the kill's reach.
- Claude Code 2.1.334 kills them itself as it stops.
- **See:** [Claude facts](../facts/claude.md).

### Claude's requests to the client

Claude can send requests back to Nushi's agent through `claudeagent`'s control protocol. Only `claudeacp` calls it. Some ask for credentials or permission.

- **Sends:** never a credential.
  - Requests for credentials are always answered "unsupported", never passed to the caller's callback.
  - These are `oauth_token_refresh`, `host_auth_token_refresh` and `remote_control_work_secret`.
  - The environment that would invite them is never set.
- **Limits:**
  - A permission request with no `CanUseTool` gets an error, never an allow.
  - A user dialog gets no answer. None is declared.
  - A request claude withdraws gets no answer either, whatever its callback returns.
  - A hook callback runs only a function the caller registered in `initialize`. An unknown id gets an error.
  - An MCP elicitation with no `OnElicitation` is declined.
  - An answer that isn't accept, decline or cancel is an error, never an accept.

### Claude's permission requests

Every permission claude asks for goes to the client. The agent never allows anything itself.

- **Limits:**
  - No answer is a deny that stops the turn. That covers a withdrawn request, a cancelled turn, and an option it didn't offer.
  - A request from work a cancel stopped is denied at once.
  - AskUserQuestion's answers go back as the tool's input.

### "Don't ask again" in Claude chats

Picking "don't ask again" writes a rule that allows future calls. A rule that says more than it shows would allow more than the user meant.

- **Writes:** one of these, worded per tool as claude-agent-acp words it:
  - the rules claude itself suggested, sent back to claude
  - or, as claude-agent-acp does, a rule of its own, kept in the project's local settings
- **Limits:** claude's suggested rules are offered only where their words say no less than they allow.
  - A file rule for any file only for a call in the session's folder.
  - Folder rules only when they reach one folder, named.
- **Limits:** Nushi's own rule is one of these:
  - a fetch's domain
  - a skill, or its prefix
  - any use of a tool with no rules of its own (WebSearch, Agent…)
- **Limits:**
  - None when an ask rule of the user's matched, or claude said not to.
  - Never one that would change the session's mode.
- **See:** `claudeacp/always.go`.

### MCP forms and pages in Claude chats

An MCP server can ask the user to fill a form or open a page. A page link could point anywhere.

- **Sends:** a form or page to the client only if the client declares that kind. Else it is declined.
- **Limits:**
  - A page only when it is https, or http on a loopback host.
  - The loopback hosts are localhost, 127.0.0.0/8 and ::1.
  - It must have a host and no user name in it.
  - Else it is declined and logged with the server's name.
  - Forms and pages both carry the server's name in `_meta.mcpServer`.

### Claude's mode, model and settings

The agent sets claude's mode, model and settings. The mode is the agent's permission control.

- It changes claude's mode, model and settings only as the client sets them. The settings are effort, fast mode and main agent.
- It sends an effort with `ultracode: true` when the session's settings turned ultracode on. Else claude would turn it off.
- Leaving plan mode (ExitPlanMode) switches claude, for the session, to the mode the user picked.
- The user picks from Auto (on a model that has it), Accept edits and Manual.

### Claude's settings files

The agent reads claude's settings as data, to show the options it follows. A repository can hold one of these files.

- **Reads:** only these keys:
  ```
  effortLevel
  a model's own, under modelSettings
  ultracode
  fastMode
  agent
  ```
- **Reads:** from the files claude merges, as claude-agent-acp reads them (since claude-acp-go v0.4.0):

  | File | Where |
  | --- | --- |
  | The user's `settings.json` | `$CLAUDE_CONFIG_DIR`, else `~/.claude` |
  | The session folder's `.claude/settings.json` | the repository's text, which claude reads too |
  | The session folder's `.claude/settings.local.json` | the repository's text, which claude reads too |
  | Managed settings, Mac | `/Library/Application Support/ClaudeCode/managed-settings.json` |
  | Managed settings, Linux | `/etc/claude-code/managed-settings.json` |
  | A settings file the session's `settings` names | from its folder |

- **Limits:**
  - A regular file only.
  - At most 1 MiB.
  - Its link is followed.
  - So a settings file can make an option show another value, but it runs nothing.
- **Not covered:** it opens each file before checking it is a regular file. So a FIFO in a folder's `.claude/` holds the session's start, as it would claude's own read.

### Claude's transcripts

The agent reads, forks and deletes claude's transcripts. A request names a session by its id.

- **Reads:** in `$CLAUDE_CONFIG_DIR`, else `~/.claude`:
  - a session's own transcript, and its subagents', to replay a load to the client
  - the start and end of the folder's sessions, to list them; every folder's when the client names none
  - the session's own, for its title
- **Writes:** only a fork: the session's copy, into the request's folder's history.
- **Writes:** deletes only on `session/delete`. It deletes that session's transcript and folder, after its claude has exited, wherever claude keeps them.
- **Limits:** a session id must be a UUID to name a file. So a request can't name a path.

### Claude session titles

The agent shows the title claude keeps, or has claude make one. Making one sends part of the chat to a model call.

- **Reads:** the title claude keeps.
- **Runs:** when there is none, it asks claude once a session to make one (`generate_session_title`). That is a model call of claude's, kept in the transcript.
- **Sends:** the last 1,000 characters of the prompts and answers, to that call.

## Codex's Go agent

### Codex's ACP agent and its process

The daemon runs `codexacp`, of the module `github.com/afrase/codex-acp-go`, for every Codex chat. Its version is pinned by `go.sum`.

- **Runs:**
  - Itself as the agent: `nushid codex-acp`, through `os.Executable`, in the data folder.
  - With the chat's environment, the login shell's ([ADR 0048](../adr/0048-agents-start-with-the-login-shells-environment.md)).
  - With `CODEX_PATH` naming the user's `codex`.
  - When npm installed `codex`, that is its native binary, found beside it in the same install (`codex.Native`).
  - Then it also passes the launcher's `CODEX_MANAGED_PACKAGE_ROOT` and `CODEX_MANAGED_BY_NPM`.
  - One `codex app-server` per agent, as the agent's plain child (the library's `appserver.Exec`).
  - On Unix, in the agent's own process group. So the daemon's kill of the agent's group takes the app-server and what Codex started in it.
  - On Windows, below the agent in its process tree.
  - On Windows an npm shim runs as node and its script (`batchfile`, Nushi's Spawn).
- **Reads:** no file of Codex's.
- **Sends:** the app-server's stderr is dropped but for its last line. It logs no prompt or text.
- **Limits:** the app-server exits once its stdin closes. It alone is killed 2 s after.
- `settings.json`'s old `goAgents` and `codexGoAgent` are ignored.
- Each settings write sets `goAgents` on. So v0.66.0 runs Codex the same way if a beta's user goes back to it.
- **See:** [ADR 0142](../adr/0142-codex-through-nushis-go-agent.md).

### Codex sign-in through its Go agent

Since codex-acp-go v0.3.0 the agent signs Codex in on `authenticate`, as codex-acp does. A key or a login page passes through it.

- **Runs:** it asks the app-server whether Codex has a login (`account/read`).
- **Sends:** for `api-key`, a key from the request's `_meta`, or the agent's `CODEX_API_KEY` or `OPENAI_API_KEY`.
  - The key goes to the app-server over its stdin (`account/login/start`).
  - Nushi never asks for this method ([ADR 0145](../adr/0145-agents-sign-in-through-their-own-login.md)'s filter).
- **Runs:** for `chat-gpt`, Codex starts its login. The agent opens the page Codex gives in the browser.
  - `open` on the Mac.
  - Nushi's own `xdg-open`, in a session of its own, on Linux.
  - The URL handler on Windows.
- **Limits:**
  - Only an http(s) URL with a host is opened.
  - It waits for Codex to say the login ended, and cancels it when the request ends.
- What Codex stores is its own.

### Codex threads and MCP servers

Each Codex thread opens with the agent's config. It can load the folder's own Codex config and run MCP servers as you.

- **Runs:** each thread opens with codex-acp's config.
  - The session's folder is trusted, so its `.codex/config.toml` loads ([ADR 0029](../adr/0029-warn-before-a-folder-runs-code-for-codex.md)).
  - The client's MCP servers are passed. Stdio ones are commands Codex runs as you.
- **Sends:** MCP servers' env values and headers go to Codex in the thread's config, over the app-server's stdin. Never on a command line.

### Codex's approvals, questions and forms

Every approval Codex asks for goes to the client. The agent answers none itself.

- **Sends:** to the client:
  - An approval, as a permission request, with Codex's own decisions as the options.
  - Plan mode's questions, as a form.
  - An MCP server's form with fields, as a form.
  - A tool's approval or a page to open, as a permission request with only the options the server lets it keep.
- **Limits:**
  - A withdrawn request, as when the turn is cancelled, is Codex's `cancel`.
  - So is a request the client can't answer.
  - A request of a thread with no session is refused the same way.
  - A client without forms gets no plan mode question. Codex hears no answer.
  - The agent opens none of their pages.

## Other agents

### opencode's process

Nushi runs your `opencode acp`, 2.0.0 or newer, found and started as every agent is. While it runs it keeps a server child of its own on 127.0.0.1, with a random port and password.

- **Runs:** stopping sends SIGTERM (`agentproc.StopBySignal`).
  - It closes its input and kills its group only once it has exited, or after the grace.
  - Its input closing alone makes it exit at once. That would leave every shell command it ran, background ones too, running with nothing over them.
  - So stopping the agent ends its background commands, a chat going to sleep included.
  - Nushi neither lists them nor stops one alone.
- **Reads:** never opencode's store: `opencode.db` in its data folder, which holds every session and its sign-ins.
  - Its sessions are listed, loaded, forked and deleted only by asking a running opencode.
  - Delete deletes one for good.
- **Sends:** no MCP server, so none of Nushi's tools ([ADR 0068](../adr/0068-an-agent-opens-a-preview.md)'s note).
  - opencode calls a client's tools from a script in its `execute` tool, and asks nothing.
  - So the user would approve nothing, and see each call only after it ran.
- **Limits:** of the commands it advertises, only `compact` is offered.
  - The others answer at once over ACP, then run a turn Nushi doesn't see.
  - That turn's permission requests never arrive.
  - One typed by hand goes out as any prompt does.
- **See:** `internal/opencode`, [opencode facts](../facts/opencode.md).

### Freehand bridge

Nushi runs your `freehand acp`, 0.1.3 or newer, through its thin ACP wrapper `nushid freehand-acp`, found and started as every agent is. Freehand 0.1.3 has no ACP config options, so the wrapper offers the model and reasoning-effort pickers itself.

- **Runs:** `freehand models`, 10 s at most, in a process group of its own that is killed whole at the time limit, its output capped at 4 MiB.
- **Limits:** at most once every 30 s in one bridge. Each chat runs a bridge of its own, so every chat that starts or reopens runs `freehand models` once.
- **Reads:** `$FREEHAND_HOME/config.json` and `$FREEHAND_HOME/models.json`, regular files only, 64 MiB at most.
- **Reads:** never `auth.json`.
- **Reads:** a session's `sessions/<id>/config.json`, and on a model pick its `transcript.json`, regular files only, 64 MiB at most.
- **Writes:** on a model or effort pick, only `$FREEHAND_HOME/sessions/<id>/config.json`, written whole and atomically, keeping its mode.
- **Limits:** the session id is checked first and the session's folder must not be a link; both files are opened, and the change and its rollback written, inside one `os.Root` of `sessions/`, and no link is followed: a `config.json` that is a link counts as no session, a `transcript.json` that is one as a session with turns (a provider switch is refused).
- **Limits:** the old file is put back if reloading the session in `freehand acp` fails.
- **Writes:** never `$FREEHAND_HOME/config.json`.
- **Sends:** no MCP server, so none of Nushi's tools ([ADR 0068](../adr/0068-an-agent-opens-a-preview.md)). Freehand exposes a client's servers only through its unprompted `bash` tool, through `freehand mcp call`.
- **See:** `internal/freehand`, [Freehand facts](../facts/freehand.md).

## Sign-in and stopping

### Agents' sign-in

On the Mac only, Nushi can start an agent's own sign-in. `SignInAgent` is macOnly.

- **Runs:** only on a click. The daemon starts a process of the agent as a chat's starts, and asks it to `authenticate` with a method it listed.
  - Only a method the agent runs itself: ACP's agent kind.
  - None with `_meta` asking for a key or a gateway.
  - None its row leaves out.
  - The agent's own login does the rest. Codex opens the browser.
- **Sends:** no credential. Nushi sees none.
- **Writes:** none of the agent's config. What the agent stores is its own.
- **Writes:** to the log, the agent and the method's id. For a sign-in that failed, also the error the agent gave.
- **Limits:**
  - The process and its group are stopped once it answers, the call ends, or 10 minutes pass.
  - One at a time per agent.
- **Not covered:** on Linux, Codex's Go agent opens its sign-in page through Nushi's opener, `xdg-open` in a session of its own.
  - So a browser it starts isn't in that group, and outlives the stop.
  - On the Mac, `open` hands the page to LaunchServices.
- **See:** [ADR 0145](../adr/0145-agents-sign-in-through-their-own-login.md).

### Stopping a background command or a workflow

Stop asks the agent to end the task. Nushi signals no process of the agent's for it.

- **Sends:**
  - To Claude's Go agent, a stop for the task by its id (`_session/stopTask`, claude's `stop_task`).
  - An agent without that call is asked in a prompt to call its `TaskStop`.
- **Reads:** whether a command runs, and how it ended, from Claude's task status, where Claude sent it.
  - That is `_meta.claudeCode.task` on the command's call, from claude-acp-go v0.5.0 on.
  - It is read from the agent's own updates, nothing more on disk.
- **Reads:** only where no status was heard, the command lines of the processes below a chat's agent.
  - Through `kern.procargs2`, or `/proc` on Linux.
  - The user's own processes only. Never logged.
  - This tells whether a command whose output file shows Claude's end line still runs.
  - It is checked once the file has stopped growing after the line.
  - The command's shell, the leader of a process group below the agent, runs exactly the call's command.
- **Not covered:**
  - An agent could start a process whose command line mimics its command. It can only keep its own command's row running that way.
  - An agent's status could as well call its own command ended, or keep it running. The row is the agent's to tell either way.
- **See:** [ADR 0065](../adr/0065-nushi-stops-background-commands-itself.md)'s amendment of 2026-11-25, [ADR 0130](../adr/0130-claudes-task-status-ends-a-background-command.md).

## Prompts and titles

### Words Nushi puts in a prompt

Nushi adds none of its own words to a prompt. The daemon's notes go in as bare tags, with checked values.

- **Sends:** the daemon's notes as bare tags, `<nushi-NAME k="v"/>`.
  - Each is its own text block before the user's, never merged into it.
  - A note says a branch was renamed or switched, the chat moved, the user stopped a background command, or the user edited a file in the preview.
- **Limits:** each value is one of these:

  | Value | Allowed |
  | --- | --- |
  | Branch name | what git accepts (`check-ref-format --branch`), after Nushi's own rules: no spaces, control characters or `..` |
  | Task id | letters, digits, `_` and `-` |
  | Path | no control or format character |
  | Folder | no line break; a folder's name may hold an emoji's joiner or a tab |

- **Limits:** `&` `"` `<` `>` in each value are written as entities, so none ends the tag early.
- **Limits:** a user's message the agent replays loses a leading run of such tags.
  - It also loses a leading run of the sentences Nushi sent as notes until 2026-11-23.
  - So sessions stay resumable.
- **See:** [ADR 0016](../adr/0016-a-worktree-per-chat.md)'s second amendment, [ADR 0084](../adr/0084-a-code-block-runs-in-your-terminal.md)'s amendment of 2026-11-23.

### Pinned messages' titles

Pinning one of the agent's messages in a Claude chat asks the chat's own claude for a short title. The title is model text.

- **Sends:** the message's first 2,000 characters to the chat's own claude.
  - Through the Go agent's `_session/generateTitle`.
  - That is claude's `generate_session_title` with `persist: false`.
  - It calls claude's fast model, on the user's own login.
  - It keeps nothing in the transcript and renames nothing.
- **Limits:**
  - It runs in the background while the chat's agent runs. Never when it doesn't.
  - Never another chat's text.
  - Never with another agent. Those get the title made from the message alone.
  - The title is kept one line, printable, about 40 characters (`agentTitle`).
- **Writes:** the title, to the chat's record. It is shown as plain text only.
- **Writes:** nothing of the title or the message to the log. A failure logs its error.
- **See:** [ADR 0085](../adr/0085-pinned-messages-kept-by-the-daemon.md).

## Side chats

### A side chat's mode

The mode is the agent's permission control, and a side chat runs tools in its chat's folder as the chat does.

- It starts in its chat's mode, and on its picks.
  - The mode is set on its session as on any open of a chat's, as Fork chat does.
  - It is read once its session has forked.
- **Limits:**
  - None opens while the chat reopens, moves or rewinds. Meanwhile the agent reports the new session's defaults until the chat's mode is back on it.
  - If the agent refuses the mode, the side chat shows the mode the agent reports, never the chat's.
  - A mode picked in it changes only its session.
  - It changes neither its chat's mode nor the mode new chats start in (`agents.json`).
  - Keep as chat keeps it.
- **See:** [ADR 0060](../adr/0060-a-chat-keeps-its-picks.md)'s amendment, 2026-11-05.

## Developer tools

### Recording claude for the parity tests

`make claude-record` is a developer's tool. Nothing of it is in the daemon.

- **Runs:**
  - The `claude` named by `CLAUDE_TEE_REAL`, never one found by itself.
  - Under Nushi's Go agent, `bin/nushid claude-acp`, built by the target.
  - The scenarios recorded until 2026-11-03 ran the Node adapter.
- **Runs:** with none of the caller's environment but `PATH`, so no login, settings or account of the caller's takes part:
  - a throwaway `HOME`, `CLAUDE_CONFIG_DIR` and `TMPDIR`
  - a dummy `ANTHROPIC_API_KEY`
  - `ANTHROPIC_BASE_URL` at `fakeapi`
  - the CLI's nonessential traffic, telemetry, error reports and updates off
- **Limits:** `fakeapi`:
  - listens on loopback only
  - refuses a key shaped like a real one (`sk-ant-…`), never logged
  - logs each call's path, model and answer, not its content
- **Writes:** `claude-tee` writes a cassette, 0600.
  - It holds the environment's names, never values.
  - It holds no values of any `env` or `headers` object in claude's arguments or frames, only their names. That covers MCP servers' tokens and the settings' env.
  - The recorder copies the good ones into testdata.
- **Writes:** the recordings keep claude's transcripts of the run (`history/`, from the throwaway config folder).
  - Never its `memory/`.
  - They hold only what the scripts and the fake API said, and the run's throwaway paths.
- **Limits:**
  - The agent's process group is stopped at the end of each run, so no `claude` outlives it.
  - A failed run's throwaway folder is kept in the temp folder for a look.
  - A scenario's `kill` step stops a process group only below the agent the run started (`proctree`). Never one found elsewhere.
- **Not covered:** what claude and the agent say is recorded as is. So a scenario's scripts must hold nothing secret.
