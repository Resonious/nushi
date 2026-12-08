# 0160. The box draws Markdown and hides its markers

Status: accepted, 2026-12-08.

## Context
The message box drew code in the code font and, since commit df6ebee13, hid inline code's backticks while the caret was outside the code, as Obsidian's live preview does. Everything else stayed plain: `**bold**` showed its stars and no weight, though the transcript shows the sent message bold. Keeping every marker visible and dimmed was proposed and turned down: with the sent message bold anyway, styling is worth it only if it reads as the backticks do.

## Decision
- **One span model** (`composer_marks.dart`'s `markRuns`): a pure function from the text to its constructs, each with its kind, its place in UTF-16 units and its markers' lengths: inline code, fenced blocks, bold, italic, both, strike, links, headings, quotes and list markers. Code is read as CommonMark reads it (a run of backticks closed by the next run as long, on one line; fences as `markdown_view` reads them, in a quote or a list item too, and indented code blocks); the rest is CommonMark's flanking rules and nesting, each construct closed on its line, an opener matching a closer of its own character and length. Nothing in code, or in a URL GFM links by itself (`https://…`, `www.…`, `<scheme:…>`), is styled further; a backslash makes a marker text; nothing after a fence still open is styled.
- **Inline constructs hide their markers** (`markPaints`, `showsMarks`): code's backticks, emphasis and strike's runs, a link's `[` and `](url)` are drawn at no size while the caret, both ends of the selection and what an input method is composing are away from the construct, and muted while one is in it or right next to it, as Obsidian's live preview shows them. A caret beside a marker always sees it, so one Backspace or Delete never takes a character that isn't drawn. A pointer's press, drag or double click keeps the markers as they were drawn until a double click's wait after it lifts (`HeldMarks`): shown at once, they'd shift the line under the pointer, and the second click or the drag would land on other characters. Each nested construct goes by its own span. The text never changes, so what's sent, copied, undone and spell checked is what was typed, and the caret still steps over a hidden marker.
- **Line prefixes always show**, muted: a heading's `#`s, a quote's `>`, a list's marker. Hidden at a line's start, the caret before and after one would be drawn in the same place, so where typing goes would be a guess.
- **No size changes**: weight, slant, decoration and color only (inline code keeps its smaller code font inside the strut's line height), so no line's height moves and the box doesn't jump. A heading is the heading weight at the body's size.
- **Every box on `ComposerText`** draws it: the composer (side chat and phone too), a subagent's box, replies, a question's text boxes, review comments, pull request and issue comments and descriptions. Not the commit message, search fields or terminals. No setting.
- **Cost**: read once per text change (about 2 ms for 200 kB of dense Markdown, 0.4 ms of prose, compiled); the paints are kept until the constructs or the ones whose markers show change.

## Consequences
- Emphasis across a line break, or with unequal runs (`***a** b*`), isn't drawn, though Markdown may render it; the box errs toward plain.
- Typing a fence above styled text unstyles it until the fence closes, as the sent message would read.
- The transcript's parser (`package:markdown`) gives no source offsets, so the box has its own small reader; the two can disagree on rare shapes.

## Alternatives considered
- Every marker visible and dimmed: turned down, as above.
- Hiding line prefixes too: the caret's place at a line's start becomes ambiguous.
- Larger headings: lines would change height as `#` is typed, and the box would jump.
