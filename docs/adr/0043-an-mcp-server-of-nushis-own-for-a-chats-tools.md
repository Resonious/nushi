# 0043. A chat's agent gets Nushi's tools through an MCP server of Nushi's own, scoped to the chat

## Context
A chat started from a Jira issue should let its agent read the issue, comment on it and move it, without the agent seeing the Jira token or reaching any other issue. ACP lets a client name MCP servers in `session/new`, `session/load` and `session/fork`; every agent must take stdio servers. Atlassian's Rovo MCP server would need the token (or an OAuth login) in the agent's hands and gives the whole site. Later, a review side chat should post comments on the diff the same way: a second tool set.

## Decision
- Nushi's tools are an MCP server over stdio, `nushid tools-mcp` (`internal/mcpserver`), named "nushi" in the chat's sessions' `mcpServers`. It knows no tool: it lists and runs what the daemon grants, asking over the daemon's socket (`/tools/list`, `/tools/call`, HTTP/2 as the app talks to it).
- It authenticates with a key the daemon makes for the chat (`internal/tools`), given in its environment beside the socket's path. A key grants that chat's tool sets and nothing else; the client token isn't accepted there, nor a key in the API's place. Keys live in memory while the daemon runs; a reopened chat gets a new one.
- Tool sets decide what a chat gets. Jira's (`internal/features/jira`), for a chat on an issue: `jira_issue` (the issue as Markdown, with its recent comments), `jira_comment` (Markdown), `jira_transitions`, `jira_transition`. Each is for that issue only; a call naming another is refused. A chat without an issue gets no server.
- The agent learns which issue its chat is for from the tools, not from a message: the server's MCP instructions ("This chat works on Jira issue SCRUM-5 (<link>). Read it with jira_issue. …") and the tools' descriptions. They name only the key and the link Nushi builds from the site and key, never the issue's summary or other text: that is anyone's with edit rights on the site, and harnesses put MCP instructions beside the system prompt, trusted more than a tool's output. What Jira holds (the issue and its comments, the workflow's moves, a status) comes only in the tools' results, between two lines with a random mark and a line saying whose text it is and to treat it as data, not instructions.
- What the agent may run is its harness's to ask (ADR 0007): Claude and Codex show their own permission prompts for MCP tools, as cards. Nushi adds no approval of its own.
- The agents' writes are kept (`jira-writes.json`: which comment or move, which chat and agent, when) and the issue view says whose they were; the log says which tool ran for which chat and whether it worked, never its arguments or result.

## Consequences
- Claude and Codex get the tools. Ante (its `serve` protocol takes no MCP servers), oh-my-pi (ignores a client's in ACP mode) and PiG (RPC mode has none) don't, nor does opencode (it takes them, but asks nothing before their tools run: ADR [0068](0068-an-agent-opens-a-preview.md)'s note of 2026-11-10): their chats on an issue know of it only what the user tells them (amended 2026-12-08: a chat started on an issue opens with the issue's link in the box as a draft, which the user sends or not; Nushi puts nothing else there and sends nothing).
- The key is visible to the agent and, since Claude Code passes MCP servers on its command line, to `ps`; anything running as the user can already read Nushi's token file (ADR 0024). The key reaches one issue's four tools for as long as the daemon runs, never the Jira token.
- A second tool set (review comments) is another `tools.Set`; the server, the key and the transport stay.

## Alternatives considered
- Rovo MCP passed to agents: the token or an OAuth session in the agent, the whole site, an admin's opt-in, and writes Nushi can't see.
- An HTTP MCP server on a local socket: not every agent takes HTTP servers (`mcpCapabilities.http`); stdio is the one all must.
- The client token for the tools server: it opens the whole API, terminals included.
