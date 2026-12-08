# Security policy

## Supported versions

Fixes go into the latest stable release (`vX.Y.Z`) and the current beta (`vX.Y.Z-beta.N`, a GitHub pre-release). Older versions get no fixes: update to the latest release.

## Reporting a vulnerability

Report it privately through GitHub's private vulnerability reporting: the repository's **Security** tab, then **Report a vulnerability**. Please don't open a public issue or pull request for it.

Include what you can of:

- the Nushi version (Settings, or `nushid -version`) and the OS;
- what an attacker gains, and what they need first (a process on the machine, a repository the user opens, a web page, a reply from GitHub or Jira, the relay, the network);
- steps to reproduce it, or a proof of concept;
- a fix, if you have one in mind.

## What to expect

The report is acknowledged on the advisory. A confirmed vulnerability is fixed in a patch release, and the advisory is published once the fix is out. You're credited in it if you want, under the name you choose.

## Scope

Nushi runs on your own machine, as you. Some of what follows from that is a documented design decision rather than a finding on its own:

- **Agents run as you**, with your own CLIs, your login shell's environment and your permissions. What an agent may do is its own permission mode's call, not Nushi's ([ADR 0037](docs/adr/0037-agents-you-set-up.md), [0048](docs/adr/0048-agents-start-with-the-login-shells-environment.md)).
- **The daemon's token is readable by anything running as you**, the agent included ([ADR 0024](docs/adr/0024-the-agent-can-read-the-token.md)).

A finding is something that crosses that line: another user, a web page, a repository's files, a server's reply or the network reaching what only you should, or Nushi doing more than [the security notes](docs/security.md) say.

## How Nushi handles what it reads, writes, runs and sends

The [security notes](docs/security.md) say it, feature by feature, with what limits each.
