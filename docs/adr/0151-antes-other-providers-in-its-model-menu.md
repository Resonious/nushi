# 0151. Ante's other providers in its model menu

Status: accepted, 2026-12-01. Builds on [0030](0030-our-own-bridge-for-ante.md) (the bridge, its options).

## Context
An Ante session runs on one provider, and the bridge listed only that provider's models. Each provider has its own, so reaching another meant opening Ante's terminal app to switch (the owner, 2026-12-01). Ante changes a running session's provider itself: `UpdateSession{provider: "<id>", model: {id}}`, seen on 0.3.2 and 0.4.1 (docs/facts/ante.md); a model sent alone stays on the session's provider, whatever its id.

## Decision
- **The model option lists every provider that is ready**, each a group under its name, the session's first: one that needs no credential, one whose key is in the environment, or one Ante has a secret or a sign-in stored for (`ante auth list --json`, which names credentials and what uses them, never a value). The session's own is always there. Providers that aren't ready stay out: a row that can only fail is no choice.
- **Picking another provider's model moves the session there**, from the next turn, as a model does. Ante keeps it in the session, so the chat is on it when it opens again; nothing is written to Ante's settings.
- **A value names its provider when there are several** (`<provider>\x1f<model>`), the session's own too, so the model picked for a chat says where it runs and a new chat started on what was last picked goes to that provider. With one provider the values are the models' ids alone, as before: nothing changes for a setup with one. A model alone is still taken, as the session's provider's.
- **The Usage page counts by the model's id alone**: the bridge names it in its usage updates (`chats.UsageReader`), not the option's value.
- The stored credentials are looked at when a session opens and when its model is picked, so a sign-in made in a terminal shows without a restart. The catalog is still read once a bridge.

## Consequences
- A chat's model picked before a second provider was ready isn't among the values any more and is dropped once; the session keeps the model Ante saved for it.
- Two providers' models of one id are one row on the Usage page.
- An Ante before 0.3 has no credential in its catalog and no `auth list --json`: it gets the one provider, as before.

## Alternatives considered
- A provider option of its own beside the model: two menus to keep in step, and a provider picked without a model has to guess one.
- Listing every provider in the catalog: fifteen of them, most without a key, each a turn that ends in "no credential".
- Reading Ante's credential files to see what's there: `ante auth list` says it without Nushi opening a file that holds a key.
