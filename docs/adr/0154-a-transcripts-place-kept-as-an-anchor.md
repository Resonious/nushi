# 0154. A transcript's place kept as an anchor

Status: accepted, 2026-12-02. Amends [0027](0027-what-lives-only-in-memory.md) (its amendment of the same day).

## Context
An update quits the app and opens the new one at once. A chat left scrolled up opened at its bottom afterwards: its place lived only in memory, as its distance from the bottom in pixels, which holds only while nothing above or below it is laid out anew. After a relaunch the window can be another width, a font or theme another size, the chat longer (it went on meanwhile) and its recent part a different number of items.

## Decision
- **An anchor, never a pixel offset**: what's kept is the item whose entry was at the view's top (that entry's first item, which stays its own as a run of calls grows), how far into the entry the view's top was, and how many items the chat had loaded (`ScrollAnchor`, `scroll_anchor.dart`; the transcript's side, putting it back and reading it, is `TranscriptAnchor` in `transcript_anchor.dart`, which the transcript calls in one line each where it opens, is left and has laid out). It's kept in `app.json` with the chat's look (`chatLooks`, ADR 0027's amendment), saved as the app goes to the back or quits, and taken when its transcript is left in the run.
- **At the end is no anchor**: a chat following its bottom (Jump to latest not showing) keeps none, and opens at its end following it, as before; so does one that needs you.
- **Put back unseen, once laid out**: the first load asks for as many items as were loaded (at most 2,000), the transcript fills in from the bottom a few entries a frame as it does for a place kept in the run, invisible meanwhile, and jumps to the entry's top plus the offset (cut to the entry's height) once the entry is laid out: no glide, and no row built twice. An anchor above what loaded is paged to once (`GetChatItems` through it); one the chat no longer has (a rewind, or a replay whose ids differ) opens at the end.
- **In the run, as before**: a chat left and picked again in the same run goes back by its distance from the bottom (`ChatState.kept`), which the layout it was taken in still holds.

## Consequences
- A relaunch onto a narrower or wider window puts the same line at the top, a little off within the entry where its text wraps differently.
- The anchor is only as stable as item ids: Nushi's copy keeps them across a daemon restart (ADR 0047), so the usual case finds it; when an agent's replay renumbers what the copy doesn't have, the chat opens at its end.

## Alternatives considered
- A pixel offset from the top or bottom: right only for the same layout, which a relaunch doesn't keep.
- Restoring the scroll after laying out the whole chat: a second layout pass of every row on a long chat, and a visible jump.
