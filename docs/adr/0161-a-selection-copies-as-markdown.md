# 0161. A selection copies as Markdown

Status: accepted, 2026-12-08. Amends [0075](0075-copy-is-nushis-own-command.md)'s "Copying rendered text" alternative.

## Context
⌘C on a list item holding bold text and code spans gave its words with no backticks, and the bullet as `•`: pasted into a prompt, a pull request or a terminal, the formatting the agent wrote was gone. 0075 turned down copying rendered text for that reason and gave `/copy` and the message's Copy, which copy a whole message. A part of one had no way to keep its Markdown, and the right-click Copy ran paragraphs together where ⌘C kept them apart. The parse keeps no positions, and a style can't tell a heading from bold, so neither the source nor the drawn spans alone can say what a selection held.

## Decision
- **A setting, Copy selected text as** (Settings › General, the Chats group): **Markdown**, the default, or **As shown**. ⌘C, Vim's `y`, `yy` and `Y`, and the selection menu's **Copy** copy in it; **⇧⌘C** (Ctrl+Shift+C on Linux) and the menu's second item, **Copy as shown** or **Copy as Markdown**, in the other, in Vim's Visual mode too. The phone has no row and keeps Markdown, with both items in its touch menu.
- **What a selection holds is read from the parse, placed by the layout.** Each drawn body of Markdown is marked with what it was built from and how (`MarkdownSource`, `MarkdownConfig`); what isn't prose (a code block, an image, a chip, a file link, a heading's mark) is marked by the builder that draws it (`MarkdownAtom`, `CodeText`). At a copy, a body holding an end of the selection is parsed again and its laid-out paragraphs matched to that parse in order, each to exactly the next slot; the writer then writes the part between the ends. A body wholly between the ends copies the text it was built from, but a live message's healed tail, and a typed message whose newlines show as breaks, which is written so they stay breaks. A body that doesn't match, or whose writing fails, copies as shown and a log line counts it (never its text, 0038).
- **One rule for markers**: with the selection's outer spaces set aside, a construct gets its markers only when the selection reaches outside its text or takes its marker glyph. A word inside bold, a code span or a code block copies bare; a list item crossed or taken with its bullet gets `- `, its own number or its box.
- **Text that isn't Markdown** (a tool's header, thinking, a reply card's lead line) is escaped as little as a parse of it needs to show the same text, each of its lines ending in a hard break so they stay lines; a reply card's quote reached out of is written as `> ` lines.
- **Reply and Side chat quote the Markdown form**, whatever the setting: the agent reads a quote as Markdown. A reply card's quote shows as Markdown in its quote's muted ink, an image as its words and a diagram as its code; cut short in the Reply box and the composer's cards, it shows the words it holds, run on, with an ellipsis. The other quotes are Markdown too (a reviewed line's fenced code, a GitHub comment, a failed check's fenced log), but the source view's Reply box, whose quote is a file's text, shows it as written.
- **Every selection of Markdown copies alike**: the transcript, the `.md` preview, a GitHub issue, a pull request's description and comments, a Jira issue (`CopySelectionArea`).
- The message's hover Copy is now **Copy message**.

## Consequences
- Nothing is spent until a copy: a body at an end is parsed once, those between not at all.
- A body whose layout drifts from its parse (a `flutter_markdown_plus` upgrade) copies as shown; a canary test draws every kind of Markdown and fails first.
- The written Markdown is normalised: `-` bullets, `**` and `*`, ATX headings, links inline.
- A code block in a quote shows as one, so a reviewed line's quote takes the bubble's width.
- Selections in lazy lists (a GitHub or Jira issue) copy only what is laid out, as before.
- A message sent before this, its quote taken as shown, now shows that quote as Markdown, as the agent read it: a code line's `__init__` turns bold. Nothing kept says how a sent quote was taken, so it can't be told apart.

## Alternatives considered
- **Mapping the selection to source offsets**: nothing carries positions; it needs a parser of Nushi's own or a fork of `package:markdown`, and the parsed text is already widened and healed.
- **Rebuilding Markdown from the drawn styles**: bold and a heading share a weight, a link's address is in a closure, a table is geometry; a theme change would break it unseen.
- **An HTML comment between two lists a join would merge**: Nushi shows HTML as text; the second list takes the other marker instead.
- **Reply quoting as shown**: the agent got `> • text`, with the code's backticks gone.
