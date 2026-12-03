# 0083. The composer's spell check is the Mac's own, asked from the app

## Context
Flutter has no spell service on macOS, so a prompt with a typo went out as typed. A mock was tried, and the pick was dotted underlines, a small menu over the word, and `⌘;`. Something has to judge the words, and a prompt is half prose, half paths and code.

## Decision
- **`NSSpellChecker`, in the app, over a method channel** (`nushi/spelling`, `macos/Runner/Spelling.swift`, `lib/speller.dart`). It already has the user's languages and dictionary, costs no dependency, and nothing leaves the Mac. The daemon isn't involved: spell check is about the window, and a phone's browser has its own. So its switch is an app preference, not a daemon setting.
- **Only words go over, never the prompt.** `scanWords` keeps prose words and skips code, paths, URLs, flags, mentions, identifiers and likely names; each distinct word is asked once, and the answers are kept by word, so a late one can't land on the wrong characters.
- **A controller draws the marks** (`ComposerText.buildTextSpan`), not `TextField.spellCheckConfiguration`. Flutter rechecks there only when the text changes, and hands the result straight to the field; whether a word is flagged depends on the caret too, and that moves without the text changing.
- **`requestChecking` works off the main thread**; a menu's guesses, asked one word at a time on a click, are the only synchronous call.

## Consequences
- A failing or missing channel means no underlines and nothing else; `Speller` calls are never allowed to reach typing.
- Which words count as wrong is macOS's call, not ours: on the Mac it was tried on "dosen't", "havent" and "Teh" pass.
- Add to dictionary writes the macOS user dictionary, for every app; Ignore lasts until Nushi quits, across chats (one document tag).
- A subagent's box, a reply box and a review comment have no spell check (until the amendment below).

## Amendment (2026-12-03): the boxes where prose goes to people
The boxes where the user writes to people are checked as the composer is: a comment box (a pull request's conversation and Files changed, a thread's reply, an issue, Jira), a review comment in Changes, a reply to the transcript and its dialog, a review's summary, and a pull request's description. The wiring is one widget, `SpellField` (`lib/spell_field.dart`), which the composer uses too: it runs the `SpellCheck` on the box's `ComposerText`, puts the menu over the field, and takes the menu's keys before the box's own, so ⏎ or the box's send key (⌘⏎ where that posts) in the open menu picks a word and never sends, and Esc closes the menu, not the box. A box's known words are its chat's agent's: `SpellChat` marks a chat's tabs and a side chat's transcript, and a box in neither (a pull request or issue on its own page, Jira) has none. The composer's rewind lock is the composer's alone (`SpellCheck.locked`). The `ComposerText` also draws code in the code font in these boxes. Left out: a pull request's title (a name), Jira's transition fields (account ids, word lists), the commit and merge messages, a subagent's box and a question's note (prompts to an agent, not prose to people), and every search and settings field.

## Alternatives considered
- **A word list in the app**: the mock's; a large asset, one language, and a dictionary of its own beside the Mac's.
- **The daemon**: no gain, a call per pause, and prompts on a socket for nothing.
- **Sending the whole prompt** to `requestChecking`: simpler, but code and paths then go to the checker and come back as hits to throw away.
