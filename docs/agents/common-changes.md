# Common changes

Read the section for your change before you start it: each one lists every place the change touches, so none is missed. Where the code goes is in [`architecture.md`](architecture.md); how it's written in [`conventions.md`](conventions.md); how it's tested in [`testing.md`](testing.md).

## An API call

Add the rpc and its messages to `proto/nushi/v1/nushi.proto` (additive only, ADR 0004: new fields and calls, never a changed meaning), `make gen`, write the handler in `internal/api/<area>.go` against an interface the feature satisfies, and call it from the `daemon_*.dart` part it belongs to.

- Bump `api.Version` in `internal/api/api.go` and `apiVersion` in `app/lib/daemon/daemon.dart` together (`remote_e2e_test` fails when they differ).
- A call only the Mac may make goes in `macOnly` in `api.go`.
- Teach `FakeDaemon` (`app/test/fake_daemon.dart`) its answer when tests need it.

## A daemon setting

A field in `Settings` in the proto (`optional`, so SetSettings leaves it when not given), its key in the `settings` struct of `internal/store/settings.go` (`settings.json`), carried through `GetSettings`/`SetSettings`; its row in the matching `app/lib/settings/settings_*.dart` page, which reads the `DaemonSettings` Settings hands it (`daemon_settings.dart`: its `value`, null until the daemon said, and `change`).

## An app preference

A `Pref` in `app/lib/settings/settings.dart` from one of its makers (`_plain`, `_set`, `_list`, `_places`, `_enum`, `_jsonMap`, `_byChat`) or its own read (one that never throws on a wrong type), with a doc comment of its own; it saves itself.

- Every pref goes in `allPrefs` (a test counts them), which only tests read (the wrong-type test goes through it).
- One kept by chat also goes in `chatPrefs`, so a deleted chat is forgotten there (a test checks the two agree).
- Tests start each with the prefs as at launch (`resetAppSettings` in `flutter_test_config.dart`).

## An agent kind

- Its package in `internal/<agent>` (CLI, page, a `Harness` type: `Info`, `Start` and the methods of each interface in `features/chats/harness.go` it can meet, and a `Local` around it for what reads its files on the Mac).
- If Nushi brings it a bridge or runs it in `nushid` (`agentproc.SelfCommand`), its subcommand's row in `cmd/nushid/subcommands.go` and `TestSubcommands`, calling the package's `ServeBridge`-like function: no `Main` in the package, no new `os.Args` check in `main`, and its protocol's messages as structs, not `map[string]any` ([`conventions.md`](conventions.md)'s Go).
- Its trust (`internal/<agent>trust`) and skills (`internal/<agent>skills`).
- Its row in `internal/knownagents` (`Harness`, `Local`, its `agents.Agent`, skills, trust, MCP) and its lines in `capabilities.go` and its test, which main and the e2e tests build from (main runs `Local`, the e2e tests `Harness`).
- A fake in `internal/acptest`.
- Its mark in `app/lib/agents/agent_mark.dart`, its words in `app/lib/agents/agent_words.dart`, `skills.dart` (where it reads skills, the line under each group) and `skills_list.dart` (where its switch acts).
- Its facts in `internal/e2e/testdata/agents.json` (which the app's `FakeDaemon` lists and `agent_facts_test.go` checks against the daemon's list).
- Its behaviour in `docs/facts/<agent>.md`.

## A view

A widget file in its feature's folder of `app/lib/` ([`architecture.md`](architecture.md)'s The app's files), built from `controls.dart` and the theme's tokens (no raw colors, corner radii or ad hoc buttons); read [`docs/design.md`](../design.md) first.

- If it takes the chat's place: a `Place` (`place.dart`; `Daemon.go` and `back`) and a branch in `main.dart`'s main area, and an `Act` in `app_actions.dart` for its key and menu item.
- Widget tests, component goldens in both themes, and renders at full size ([`testing.md`](testing.md)'s Goldens and Renders).
