# AGENTS.md

How to work in Nushi's code, for every agent (Claude Code reads it through `CLAUDE.md`). This page holds what Nushi is, the rules every task obeys, and which page to read before each kind of work; the detail is in [`docs/agents/`](docs/agents/) and the docs it names.

## What Nushi is

An agentic development environment for macOS and Linux: coding agents (Claude, Codex, Ante, Pi, PiG, oh-my-pi, OpenCode, Freehand) run as chats. The daemon, `nushid` (Go, `cmd/nushid`), runs each agent as the user's own CLI over the Agent Client Protocol and keeps chats, worktrees and terminals; the app (Flutter, `app/`) is the window, talking to it over Connect RPC (`proto/nushi/v1/nushi.proto`); the phone is the same app on the web, through the relay. The parts, the layering and the repository map: [`docs/agents/architecture.md`](docs/agents/architecture.md).

**Principles**: Chats belong to the agent: its history is the source of truth, and a chat resumes in a terminal (and a terminal's session opens in Nushi); Nushi keeps a read-only copy of each transcript as shown, for what the agent no longer replays (ADR 0047). The harness owns permissions: the agent's own mode is the only control, its prompts and questions (Claude's AskUserQuestion) are answerable cards, and Nushi never answers them. Nushi is unopinionated: options and warnings, few enforced flows.

Plans are [GitHub issues](https://github.com/afrase/nushi/issues), decisions to revisit in [`docs/roadmap.md`](docs/roadmap.md), security notes in [`docs/security.md`](docs/security.md) and its pages in [`docs/security/`](docs/security/), dependencies, releases and working notes in [`docs/development.md`](docs/development.md).

## Rules

- **Commits**: one change a commit on `main`. The subject is short (72 characters at most) and says what changed; the body says why. No step numbers (retired 2026-10-29), no row in `docs/history/` (a frozen archive) and no line counts.
- **Size tripwires**: about 500 changed lines a commit (tests included, generated code not) and about 400 lines a source file. Crossing one is allowed: say what pushed it in the commit's body, and split a file along its seams when it grows past. `make lines` counts the hand-written lines when you want to look.
- **Commit messages**: a `Co-Authored-By` line is fine; never a `Claude-Session:` trailer or a session URL, in commits, PR titles or PR bodies. A PR's title and body carry no attribution line of any kind.
- **Pushing**: work in your own git worktree and commit by path; `make check`, rebase on `origin/main`, `git push origin HEAD:main`. Never force-push or rewrite pushed history. Without push access, open a pull request against `main` instead ([CONTRIBUTING.md](CONTRIBUTING.md)).
- **`make check` before every push**: the lint, every test and the desktop build, all run even after a failure; its output is short with the verdict last, so don't pipe it ([`docs/development.md`](docs/development.md)'s Lint).
- **Real data and credentials**: never touch the real data folder (`~/Library/Application Support/Nushi`) from a test or a dev run (without `NUSHI_DATA`, `make run` and `make stop` use it); never use real credentials in tests (fakes instead) unless a task's prompt allows it; never print, log or store a token; never erase or set the machine's fish variables (`env -u` keeps one out of a child).
- **No synthetic input**: never send clicks, keystrokes or mouse events to a running app, the installed Nushi or a dev build, idle or not. Test through the daemon's API, widget tests and goldens.
- **Invented sample data**: sample data in tests, fixtures, goldens and docs is invented. Never copy a name, path, title, ticket key or sentence from a real case, this machine's included; describe the case, then make the data up.
- **A made-up key is joined at run time**: a test that needs a string shaped like a vendor's key (`sk_` + `live_…`, a GitLab or npm token, a SendGrid or Shopify key) writes it as two string parts joined in the source, never as one literal: GitHub's push protection refuses a push that holds one whole, made up or not.
- **Security-sensitive changes** (what reads, writes, runs or sends on the user's behalf) add or update their entry in the right page under [`docs/security/`](docs/security/), in the entry format, in the same commit ([How to add an entry](docs/security.md#how-to-add-an-entry)).
- **Stop what you start** (dev daemons, apps, simulators, relays) before you report, and remove its temp folders.

## Read this before you…

| Before you… | Read |
| --- | --- |
| find your way, add a package or file, or cross a layer | [`docs/agents/architecture.md`](docs/agents/architecture.md) |
| build, run a dev daemon, or use a `make` target | [`docs/development.md`](docs/development.md)'s What you need and Make targets |
| do any UI work | [`docs/design.md`](docs/design.md), then [`docs/agents/conventions.md`](docs/agents/conventions.md)'s Dart and the UI |
| add a view | [`docs/agents/common-changes.md`](docs/agents/common-changes.md)'s A view |
| add an API call | [`docs/agents/common-changes.md`](docs/agents/common-changes.md)'s An API call |
| add a daemon setting | [`docs/agents/common-changes.md`](docs/agents/common-changes.md)'s A daemon setting |
| add an app preference | [`docs/agents/common-changes.md`](docs/agents/common-changes.md)'s An app preference |
| add an agent kind | [`docs/agents/common-changes.md`](docs/agents/common-changes.md)'s An agent kind |
| write Go or Dart, or a comment | [`docs/agents/conventions.md`](docs/agents/conventions.md) |
| name something users see | [`docs/glossary.md`](docs/glossary.md) and [`docs/agents/conventions.md`](docs/agents/conventions.md)'s Comments and words |
| silence a lint report | [`docs/agents/conventions.md`](docs/agents/conventions.md)'s Lint exclusions |
| write or run tests | [`docs/agents/testing.md`](docs/agents/testing.md) |
| change a golden or look at a view | [`docs/agents/testing.md`](docs/agents/testing.md)'s Goldens and Renders, and [`docs/development.md`](docs/development.md)'s Goldens and renders |
| ship a change people see, a decision, a plan or a vendor fact | [`docs/agents/conventions.md`](docs/agents/conventions.md)'s Docs |
| add a dependency, or fix Claude's or Codex's Go library | [`docs/development.md`](docs/development.md)'s Dependencies and ACP |
| read CI or run the tests on Linux or Windows | [`docs/development.md`](docs/development.md)'s CI |
| try an agent, a TUI or the phone by hand | [`docs/development.md`](docs/development.md)'s Working notes |
| look up a past decision | [`docs/adr/README.md`](docs/adr/README.md) |
