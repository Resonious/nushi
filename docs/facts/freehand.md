# Freehand facts

What Nushi depends on, from reading `microsoft/FreeHand`'s source at 0.1.3 (`main`, read 2026-12-08: `src/freehand/acp.py`, `session.py`, `cli.py`, `control.py`, `mcp.py`, `runtime/auth.py`, `docs/acp.md`, `docs/config.md`, `docs/security.md`, `tests/test_acp.py`). Not run live against a model or real CLI here: everything below is **read** from source.

## Agent facts (Freehand 0.1.3)

**Start and version (read)**
- `freehand --version` prints `freehand 0.1.3` and exits 0 (`cli.py`).
- `freehand acp` speaks ACP v1 as newline-delimited JSON-RPC on stdio (`acp.py`).
- Nushi asks for `0.1.3` (`freehand.Min`), the version that added `freehand acp`.
- Home folder: `$FREEHAND_HOME`, else `~/.freehand`. `config.json`, `auth.json`, `skills/` and `sessions/` live there.

**initialize (read)**
- `protocolVersion` 1, `agentInfo` `{"name": "freehand", "version": "0.1.3"}`, `agentCapabilities`: `loadSession: true`, `promptCapabilities: {image: true, embeddedContext: true}`, `mcpCapabilities: {http: true, sse: false}`, `authMethods: []`.
- No `sessionCapabilities` (no `session/list`, `fork`, `close`, `delete`, or `resume`) and no `configOptions`, `modes` or `models` from `freehand acp` itself. Nushi runs Freehand through a thin wrapper (`nushid freehand-acp`) that proxies `freehand acp`, lists models with `freehand models` (or the active connection's saved `models` in `config.json`), exposes `model` and `reasoning_effort` config options, and updates `$FREEHAND_HOME/sessions/<id>/config.json` before reloading the session in `freehand acp` (suppressing the duplicate replay updates; if a future Freehand returns native `configOptions`, the wrapper passes them through unchanged).
- The format of `freehand models`' output was not recorded. The wrapper (`parseModelsOutput`) takes one model per line, `<slug>` or `<slug>  (<display name>)` (two spaces), and skips a line whose slug holds a space, a control character or a parenthesis, so a heading or a warning there isn't offered as a model.
- Sign-in is in a terminal: `freehand login`. Nushi does not read `auth.json`.

**Sessions (read)**
- `session/new` requires an absolute `cwd` and creates a session under `$FREEHAND_HOME/sessions/<id>/`.
- `session/load` replays saved user messages, assistant thoughts, text, images and tool calls before answering, and checks that `cwd` matches the saved session's directory.
- Errors on `session/load`: an unknown session id returns `-32602` (`InvalidParams`) `"Session not found."`, not `-32002` (`freehand.Harness.Gone` checks for `-32602` with `"session not found"`). A mismatched `cwd` returns `-32602` `"cwd does not match the saved session directory."`. A session already open in another Freehand process returns `-32000` `"Session is running in another Freehand process."`.
- In a terminal, `freehand --resume <id>` resumes a session.

**Turns and tool calls (read)**
- Freehand has a single `bash` tool, with **no sandbox and no permission prompts**: every command runs as the user without asking.
- Streams `agent_thought_chunk`, `agent_message_chunk`, and `tool_call` / `tool_call_update` updates; supports prompt images and embedded context.
- `session/cancel` cancels an active turn and stops running commands.

**Stopping (read)**
- Closing stdin (EOF) or sending SIGTERM cancels any active turn, cleans up running commands and exits 0, so Nushi's default stdin-close stop suffices.

**A client's MCP servers (read; Nushi hands Freehand none)**
- `freehand acp` accepts stdio and Streamable HTTP `mcpServers` on `session/new` and `session/load`, but does not expose them as native tools: it makes them reachable only via `freehand mcp tools` / `freehand mcp call` invoked through its `bash` tool, with no permission prompts and no structured MCP tool call names.
- So what ADR 0068 needs (the harness asks, the card names the file) cannot hold, and `ClientMCP` is off: a Freehand chat gets none of Nushi's tools.

**Trust and what a folder brings (read; `internal/freehand/trust.go`)**
- Freehand has no project configuration: a repository cannot set options, register hooks, or add MCP servers, and git commands run with `core.fsmonitor=false`.
- `AGENTS.md`/`CLAUDE.md` and project skills load only when the project is marked `"trusted"` under `projects` in `$FREEHAND_HOME/config.json`. The project key is `git rev-parse --show-toplevel` for the resolved `cwd` (matching `skillfile.Top(resolved)`), or the resolved `cwd` outside git.
- Starting over `freehand acp` never auto-trusts a folder: trust is granted by running `freehand` in a terminal in that folder.
- Because an untrusted folder runs no code on open, `freehand.Trust` shows no trust card.

**Skills (read; `internal/freehandskills`)**
- Where, highest precedence first:
  1. `<cwd>/.freehand/skills` (`project`, trusted only)
  2. `<cwd>/.agents/skills` (`shared`, trusted only)
  3. `<repo-root>/.freehand/skills` (`project`, trusted only, when `cwd` is inside a git repo and differs from root)
  4. `<repo-root>/.agents/skills` (`shared`, trusted only, same)
  5. `$FREEHAND_HOME/skills` (`user`, always)
- Intermediate directories between `repo-root` and `cwd` are not searched, and `~/.agents/skills` is not read.
- Format: `<root>/<dir>/SKILL.md`, with optional YAML front matter (description is not required). `disable-model-invocation: true` keeps the skill out of model auto-invocation (`user-invocable-only`).
- Project and shared skills in an untrusted folder are shown as `"untrusted"`.
- Freehand has no setting to switch an individual skill off (`NoSwitch`), so Nushi refuses `SetSkillOn`.
