# 0157. Vim keys in the transcript

Status: accepted, 2026-12-04. Amends [0121](0121-type-to-write.md) (letters in the transcript while the mode is on).

## Context
Text in the transcript could be selected only with the mouse. A keyboard user had no way to copy a sentence of the agent's answer, reply to one line of a code block or send a paragraph to a side chat without leaving the keys. The ask was Vim's keys: a cursor moved by `h j k l` and words, Visual mode to select. In the box, though, Esc stops a turn and Esc Esc opens Rewind, and a Vim user presses Esc out of habit, often more than once. The design (2026-12-04, in the review folder) was checked by three reviews and a spike of widget tests on Flutter 3.50.1.

## Decision
- **A setting, Vim keys** (Settings › General, the Chats group), off at first, the desktop's only (`!kIsWeb && vimKeys.value`), read live: turning it off leaves the mode at once. With it off nothing changes anywhere, but for one fix the mode needed that holds for the mouse too: a message's hover row is out of the transcript's selection for everyone (below).
- **No key of its own and no action.** With the setting on, Esc in a chat's message box enters **Normal** mode, as Esc leaves Insert in Vim (an open completions list takes that Esc first and only closes); so does Esc with the transcript focused, and an Esc nothing else in the chat took. The side chat's box enters its own transcript. Other focused things keep their Esc: a terminal, an editor, a dialog, a menu, the find bar, the Reply box.
- **Esc never stops and never rewinds with the setting on.** Esc in Visual goes back to Normal; Esc in Normal does nothing but flash the hint. **⌃C stops the turn** (the same `stopTurn`), from the box or the transcript, on every platform. Where Control is the command key (Linux, Windows) Ctrl+C still copies when there is something to copy: a Visual selection, a mouse selection, or text selected in the focused field. On the Mac ⌘C copies and ⌃C always stops. Stop's key text in the chat's menu, the palette and Stop's tooltip is read as it shows; Rewind has no key while the setting is on and stays in the chat's menu and the palette. Settings › Keyboard shortcuts' fixed keys follow, and a binding can't take ⌃C then.
- **Leaving**: `i`, `a`, `A`, `I`, or a click on the box. No toggle key. Focus moving anywhere else ends the mode, but to the Reply box `r` opened; the app going to the background and back keeps it.
- **Keys** (Normal; the same extend in Visual): `h l` by grapheme, `j k` by screen line keeping the column, `w b e` by Vim's word classes, `0 $` the logical line, `{ }` the block, `gg G` the first and last character loaded, ⌃D ⌃U half a view; `v` Visual, `V` Visual line, `o` swaps the ends, `iw aw ip` text objects; `y` (and ⌘C) copies with lines, `r` opens the Reply box on the selection, `s` asks a side chat. A key with no meaning or Esc in Normal is swallowed, never typed into the box, and flashes a hint. App keys with ⌘, Ctrl or Alt pass on, but ⌃D, ⌃U and ⌃[, which the mode takes. Settings › Keyboard shortcuts lists them in a "Vim keys" group while the setting is on.
- **The cursor goes where the mouse can select**, in reading order: a file chip is one stop; disabled text (a code block's header, a message's hover row, now under `SelectionContainer.disabled`), diffs, images and folded content are skipped.
- **How it is built**: the cursor is the app's (an entry's key and an offset in its flattened text), never Flutter's; Visual sends Flutter's own selection edges at points the app computes, through the root selection delegate under the transcript's `SelectionArea`, with scroll physics that turn edge scrolling off while the mode is on. A press walks the cursor's entry and its neighbours only; each frame checks the selection while Visual is on, and sends it again one frame later when streamed text moved it. Pacing holds while the mode is on, and tool titles show whole then rather than typing out; a mouse selection holds pacing only, as before.
- **Seen**: a block cursor at 40% of the text's colour (a ring round a chip), a 2-point focus ring inside the transcript and a pill at its bottom left naming the mode with the keys that matter, kept left of the Jump chip; a hint flashing turns it amber.
- **Logs** (ADR 0038): the mode on and off, what acted and how many characters; never the text.

**Amendment (2026-12-05): counts, more motions and text objects.** A count before a motion repeats it (`3j`, `5w`, `2}`), stopping where the motion stops; `$` and `yy` take it as lines; `0`, `^`, `gg`, `G` and ⌃D ⌃U ignore it (Vim's `10G`, an entry by number, means nothing in a transcript). `0` is the line's start unless a count is being typed. Added: `W B E` (words of anything but blanks), `^`, `ge` `gE`, `f t F T` on the cursor's logical line with `;` `,`, text objects `iW aW` and `i a` with a quote (`"`, `'` or a backtick) on the line or a bracket (`() [] {} <>`) round the cursor in its entry or after it on its line, and `yy` `Y` copying the cursor's logical line from Normal with the "Copied" toast. Keys are read as a sequence of one or two through a table from keys to named actions, built once, so a press is a few lookups and a key can later be another. The pill shows what is pending (`12`, `3g`, `f`, `i`) in the hints' place. A count started while a question card waits says "Click the question to answer" beside it: the digits stay counts, as a Vim user expects, and the card's own keys still need its focus.

## Consequences
- Esc's meaning depends on a setting: Stop's tooltip, the palette and the shortcuts page say which key stops.
- One frame may show a selection empty or wrong when the selected message itself changes while streaming.
- Dispatching edges through the root selection delegate is not Flutter's public contract; a canary test fails on an upgrade that changes it.
- The mode's keys are the transcript's: letters typed there with the mode on no longer go to the box (0121).
- A message's hover row is under `SelectionContainer.disabled` whether the setting is on or off: a mouse selection across a hovered message no longer takes in its time ("5m ago"), which a copy held before.

## Left out
- Operators, registers, `.`, `p`, `x`, `d`, `c`: the transcript is read-only. A count on a text object or `v`.
- Vim editing in the message box and in the code editor: a separate project, not wanted yet.
- `/` `?` `n` `N` `*` `#`, `[[` `]]`, `H M L`, `zz`, sentence motions `(` `)`, `%`, ⌃V block selection, marks and `gv`.
- Folded content: the cursor doesn't open a fold; `gg` doesn't load earlier messages.
- Subagent and workflow panes, and the phone.

## Alternatives considered
- **A key of its own to enter (⇧⌘K) and an action in the palette**: a second way in a Vim user wouldn't reach for, and Esc's stop would still catch a reflex.
- **Esc in Normal back to the box**: two or three Esc presses would then stop the agent.
- **Unknown letters typed into the box, leaving the mode** (0121's rule): a typo would type into the draft and leave the mode.
- **Flutter's own keyboard selection moves**: they break after a widget span and keep the moving edge private.
