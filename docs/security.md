# Security notes

What Nushi reads, writes, runs and sends on your behalf, and what limits it. This page is the way in. The entries live in the topic pages below, one page per area.

## Trust model

Trusted:

- **You.** Processes that run as you are outside the threat model ([ADR 0005](adr/0005-clients-authenticate.md)).
- **Your agents.** They run as you, with your login shell's environment, secrets included ([ADR 0037](adr/0037-agents-you-set-up.md), [ADR 0048](adr/0048-agents-start-with-the-login-shells-environment.md)).
- **The agent's own permission mode.** It is the boundary that holds for what an agent may do ([ADR 0024](adr/0024-the-agent-can-read-the-token.md)). Nushi never answers an agent's permission prompts.
- **The client token.** Any client with it can call the daemon, and a paired device is a full client. Anything running as you, the agent included, can read it ([ADR 0024](adr/0024-the-agent-can-read-the-token.md)).
- **Pages an agent writes.** Previews follow one rule: "we can trust what the agent writes and it's the user's responsibility".

Not trusted:

- **What a repository holds.** Files someone else chose, such as a repository's settings, a skill or a file a model names, are read only as regular files, within size limits.
- **What a folder loads into an agent.** A trust card shows it before the agent starts in that folder.
- **Text from GitHub and Jira.** Other people write it. Nushi shows it as plain text and hands it to agents as data, never as instructions.
- **Sites' pages.** A browser tab's page can't reach this Mac or the local network, unless you let that site through.
- **The relay.** It only passes Noise messages, encrypted end to end, and keeps nothing ([ADR 0033](adr/0033-the-relay-is-a-dumb-pipe.md), [ADR 0034](adr/0034-noise-between-phone-and-daemon.md)). A relay that also serves the phone's web app is trusted for code, so use one you run.

## Pages

| Page | What it covers |
| --- | --- |
| [The daemon, its socket and token](security/daemon.md) | The client token, what any holder of it can call, uploads, the launch helper, and bytes that aren't UTF-8. |
| [Agents and how they run](security/running-agents.md) | Agents run as you with your shell's environment; the Go ACP agents for Claude and Codex, sign-in, stopping, and what agents send. |
| [Trust cards and what a folder brings](security/trust.md) | What a folder's config loads into each agent without asking, and the trust card that shows it first. |
| [Files and folders](security/files.md) | How Nushi reads files someone else chose, project icons and tile images, editing in the preview, and scratch folders. |
| [Git and worktrees](security/git.md) | How git runs, the diffs, dots and blame with no click behind them, stage, commit and push, and related worktrees. |
| [Terminals, code blocks and dev servers](security/terminals-and-servers.md) | Running a code block, a `!` command's terminal, what terminal output can do, launch files and dev servers. |
| [MCP servers, skills and plugins](security/mcp-and-skills.md) | Masking secrets in agents' MCP config, who may change servers, sign-in, and how skills and plugins are listed and written. |
| [Chats, transcripts and history](security/chats-and-transcripts.md) | Agents' transcripts, Nushi's copies, searching sessions, Claude's workflows, chat images and agents reading other chats. |
| [Logs and what is kept](security/logs-and-kept-data.md) | The log's redaction, the daemon's and app's files on disk, drafts, window state, themes, fonts, usage and spell check. |
| [GitHub and Jira](security/github-and-jira.md) | Where tokens come from and go, how others' text is shown and sent to agents, merging, editing and the keychain. |
| [Remote access, the relay and the phone](security/remote-and-phone.md) | The Noise key, pairing, Revoke and reset, the phone web app's key and CSP, the relay's host, and Web Push. |
| [Web views, previews and diagrams](security/web-views.md) | Mermaid, the show tool, page previews, browser tabs and the local-network block, find in a page, and pages on Linux and Windows. |
| [Updates, releases and signing](security/updates-and-releases.md) | The update check, Homebrew updates, the relay's self-update, the release workflow's tokens, release signing, and known advisories. |
| [Linux and Windows](security/linux-and-windows.md) | What differs off the Mac: data folders, /proc, the Windows DACL and job objects, D-Bus, runners, notifications and spell check. |

## How to add an entry

A security-sensitive change adds or updates its entry in the same commit ([AGENTS.md](../AGENTS.md)).

1. Pick the topic page the change belongs to. Start a new page only when none fits, and add it to the table above.
2. Add or update the entry in this format:

   ```markdown
   ### <Name of the thing>

   One or two sentences: what it does and what could go wrong.

   - **Reads:** ...
   - **Writes:** ...
   - **Runs:** ...
   - **Sends:** ...
   - **Limits:** one bullet per limit, numbers exact.
   - **Not covered:** what it knowingly leaves open.
   - **See:** ADR links, code paths.
   ```

3. Leave out a label that has nothing under it.
4. Put long lists of fixed values, such as paths or names, in a code block or a small table.

Style:

- One idea per bullet, at most about 30 words.
- Plain words and short sentences. No parentheses inside parentheses.
- Keep every limit, number, path, file mode, setting name, API call name and ADR number exact.
- Say how it works now. How it used to work belongs in the ADR: link it.
- Sample names are invented, never real people's, hosts or tickets.
