# 0156. sumi: a code view and editor of Nushi's own

Status: accepted, 2026-12-03. Amends [0152](0152-one-matcher-and-one-sliced-search-for-every-find.md) (the current match in a read-only file); [0096](0096-editing-in-the-preview.md) is amended when editing moves (S4).

## Context
A file in the Files pane showed in one of two views: re_editor for a file the editor can take, and Nushi's `SourceView` for the rest (over 1 MiB up to 5 MiB, not UTF-8, a lone CR, mixed endings, no write permission, hard links, pretty-printed JSON). Neither did the job well. re_editor walks its lines from the first (find counted for 11 s in a large file), needs workaround files for its scroll, find, floor and overlays, gives the input method a text field's whole text, keeps one line ending and drops history on a change from disk, and its folding was turned off. `SourceView` builds a widget per line, cuts a line at 5,000 characters, highlights nothing past 200,000, has no caret, no keyboard selection and no semantics. The design is `editor-spec_v3` (2026-12-03, in the review folder), checked against probes of the row model, keys, input methods, the web and the save contract.

## Decision
- **One package, `packages/sumi`**, self-contained: Flutter only (no Material or Cupertino; the app passes its look in through `CodeTextTheme`), no import from the app, no highlighter of its own. One widget, `CodeText`, reads and edits; `readOnly` is a live flag on its `CodeTextController`. It replaces `SourceView` on the desktop and the re_editor editor; the phone keeps `SourceView`.
- **A pure-Dart core** (`package:sumi/core.dart`, compiles for the web): a document of line leaves with each line's ending kept, change sets, transactions, a selection, undo history, folds, rows and words, and one background worker per document behind an `Executor` (an isolate on the desktop, idle slices on the web, a `SyncExecutor` in tests).
- **One render box** lays out and paints the rows in view only, through a cache of paragraphs; long lines in chunks, never cut; tabs, control and bidi characters through a display map; gutters for the numbers and the host's columns (Blame, change marks); find's hits as the host's marks; code on a fill re-inked as ADR 0086's amendment has it.
- **The host keeps what is the app's**: the theme, highlighting (`nushiSyntax` over re_highlight, `syntax_spans.dart`), find (`find_marks.dart` over `packages/find`), the menu, change marks, Blame, the kept place and the save session.
- **Costs are counted, never timed**: the package's tests count shaped lines, paragraphs, layouts and records (`CoreStats`, `CodeTextStats`) against bounds a 5 MB, 300,000-line file must keep.
- **In stages, each through a pull request and a beta**: S1 the core; S2 the read-only view on the desktop (`codeTextReadOnly` in `preview.dart`, which a patch release sets false to bring `SourceView` back; the app's tests run under both values until S6); S3 folding in the read-only view (a fold column between the change marks and the text, reserved since S2, with its chevrons and the `…` chip painted as an editor's gutter, `docs/design.md`; Fold and Unfold on ⌥⌘[ and ⌥⌘], Ctrl+- and Ctrl+= on Linux and Windows, settable; Fold all and Unfold all in the right-click menu and the palette; a folded row shows its hidden lines' strongest change mark, ADR 0131's amendment, and a Blame run whose first lines are hidden is named on its first shown row; folds kept across a relaunch in `file_folds.dart`, ADR 0027's `fileFolds`); S4 editing behind the Settings switch "New code editor", off by default; S5 the switch on by default; S6 re_editor, its workaround files and the switch gone.
- **Read-only files behave as a text field does**: a caret the arrows move, keyboard selection, a triple-click selects a line, a right-click outside the selection moves the caret, and the selection is kept through a change from disk. **ADR 0152 amended:** in a read-only file too, find starts at the first match after the caret and the current match is selected, kept selected once the bar closes, one rule in both modes.

## Consequences
- A read-only file's whole text is read into the document and its worker when it opens (about three times `SourceView`'s open in the debug find bench, 1 MB), and only what shows is laid out after.
- Find counts matches past 5,000 characters on a long line, which `SourceView` cut away.
- Japanese and English mixed keep one baseline grid: the code font's strut is forced, and a wide character's measured advance sets its cells.
- Two read-only views stay in the tree until S6.

## Alternatives considered
- **Fixing re_editor**: its line model, input client and scroll are the problems, and a fork would be ours to keep anyway.
- **Another package**: `flutter_code_editor` builds on `TextEditingController`, whose text is only the unfolded part, so fold state leaks into what the input method sees; super_editor is a document editor, not a code view.
- **`SourceView` for every file, edited by `EditableText` per line**: a selection across lines and an input method's window both need one model of the whole text.
