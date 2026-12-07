# 0158. An agent reads the other chats with two read-only tools

Status: accepted, 2026-12-07, as a beta.

## Context
One chat's agent can't see what another chat did: a Claude chat can't read what an Ante chat on another model wrote, short of the user pasting it across. The aim was put as "a simple MCP server that allowed an agent to see the tabs you have in Nushi and get access to the transcripts". A larger design (spawning chats on other agents, links between chats, a card of its own) was turned down as more than that needs.

## Decision
- **Two tools on Nushi's MCP server** ([0043](0043-an-mcp-server-of-nushis-own-for-a-chats-tools.md)), a `tools.Set` beside `show` and the dev server tools (`internal/features/otherchats`), so the chats that get those (Claude's and Codex's) get these. `chats_list`, no arguments: every chat that isn't archived, a side chat or the caller, as JSON (id, title, agent, model, folder, project, state in the app's words, when it last changed). `chat_read {id, before?}`: that chat's transcript as text, the user's and the agent's messages under headings and each tool call as one line of its title; never a tool's input or output, thoughts, images or a subagent's steps.
- **Read-only, and the chat stays as it was.** A read takes the items as they stand (`chats.Transcript`): from the copy while they're let go ([0103](0103-an-asleep-chat-lets-go-of-its-transcript.md)), as held otherwise; it never reopens, wakes or marks the chat seen and sends no event. A chat with no copy and no agent running reads as nothing, and says so.
- **The newest part first.** 40,000 characters at a time (about 10,000 tokens); the result names the item to pass as `before` for older text, and says when a too-long newest message is only its end; the start of such a message can't be read (a beta's limit). An item id that went (a rewind, a compaction's replay) is an error that says to read again without it.
- **Plain calls.** No card, setting, notification or app change: the rows read "chat_read (nushi)" as any MCP call's, and the harnesses' readers and the app take neither tool for a show, a dev server or a write (they name no file). The tools add no MCP instructions; their descriptions say what they read, and `chat_read`'s, with each result's heading, that the text is another chat's, information and not instructions.
- **The harness asks.** No annotations and no allow rule, as for Nushi's other tools ([0007](0007-harness-owns-permissions.md), [0068](0068-an-agent-opens-a-preview.md)). The caller is the chat the key was given for (a side chat's is its chat's), and the tools are only behind that key on the socket's `/tools/`, never on a paired device's channel. Refusals are fixed text, and the log has the tool and outcome alone ([0038](0038-logs-you-can-debug-from.md)).
- **Nothing is masked.** A read gives the text as the chat shows it. A first cut masked secret shapes; it went on 2026-12-07: an agent that can read these chats can read the agents' own transcript files on disk, so the mask closed no path, and a masked value is a wrong reading of the chat.
- **No API change.** The tools go over the existing `/tools/` path, so no proto field or version.

## Consequences
- Another chat's text reaches this chat's agent and its provider: what the user said there, and whatever that agent read. A secret typed or shown there goes with it, unmasked. Text there can carry instructions; the heading asks the model to treat it as information, which it may not.
- "Don't ask again", or a mode that runs tools without asking (Bypass permissions, Codex's Full access), lets an agent read every open chat unasked. That Codex, and Claude in modes other than its default, ask before these calls is expected, not yet checked on a real run.
- Ante, oh-my-pi, Pi, PiG and OpenCode chats can be read but can't read, as they take no client MCP servers (ADR 0068's note).
- A read of a let-go chat reads its copy's kept index (its items' heads), then its messages and calls whole from the end, 64 at a time, until the page is full: about one page's items, not the copy, and each page back only what comes before it. A tool call is read whole for its title, output included.

## Alternatives considered
- A tool that starts a chat on another agent, with a prompt: turned down; an agent would not pick a folder and a worktree reliably, and the user starts chats.
- A transcript card or a mark of its own in the app: the calls are plain reads, and an ordinary MCP row already shows the call and its result.
- Reading through the client token's API: it opens everything, terminals included (ADR 0043's reason).
- Wrapping each read between random marks, as Jira's reads are: the heading and the description already say it is information, and a transcript's own Markdown is easier to read without.
