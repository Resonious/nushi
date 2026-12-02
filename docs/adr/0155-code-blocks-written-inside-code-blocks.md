# 0155. Code blocks written inside code blocks

Status: accepted, 2026-12-02.

## Context
A reply copied from the transcript holds fenced blocks. Pasted into the box and wrapped in a block of three backticks, it is Markdown that CommonMark reads otherwise: inside the outer block a line such as ```` ```go ```` is code (a closing fence has no info string), but the inner block's bare closing fence closes the outer one; what follows shows as prose, and the last fence opens an empty block that never closes. Models write the same nesting. The correct Markdown is an outer fence longer than any run inside it, or one of tildes. The parser is `package:markdown`, which the app doesn't own.

## Decision
- **Nushi's own fences are safe**: every place that wraps text it didn't write in a fence takes one longer than any run inside (`fenceFor` in `markdown_view`, `mdwrite.Fence` in Go, the ACP libraries' own).
- **The box helps, visibly** (`app/lib/fences.dart`): a paste into an open fenced block, or a fence typed to end a block holding blocks with a language, lengthens that block's own two fences in the same edit (one undo step); a too-short fence typed inside a lengthened block takes its length unless it ends a block inside. Inner fences are never touched, nor a command's text. What's sent is the box's text as shown.
- **The renderer forgives one shape** (`widenedFences`, a pass before parsing): inside a block, a fence line of the same character, at least as long, with an info string opens an inner block and the next bare fence closes that one. When such a block closes by this reading, its fences are lengthened to one more than any run inside, so the parser reads it whole and Copy gives back the text with its inner fences. A block with no such line reads exactly as CommonMark has it; one this reading never closes is left as CommonMark reads it, and so is everything after it, unless the message is still streaming in, when the open block's opening fence alone is lengthened. One pass over the lines, none for text without a fence, once per text (kept with the parse).

## Consequences
- A bare block inside a bare block (no language on the inner opener) still draws as CommonMark reads it: two blocks with prose between. It can't be told from two blocks with text between, which a message may hold on purpose; the box's paste rule keeps new messages right.
- A block whose content is meant to show a fence line with a language and then a bare fence (a Markdown lesson written with three backticks around three) now draws as one longer block. No Markdown in the repository nor any test's string reads differently (`fences_corpus_test.dart`).

## Alternatives considered
- Rewriting the message at send time: the agent would get text the user didn't write.
- Guessing for bare inner blocks from the message's shape (first and last lines fences, an even count): it turns every message of two blocks with text between into one block.
- Changing the parser: not ours; a pass over the source keeps it as it is.
