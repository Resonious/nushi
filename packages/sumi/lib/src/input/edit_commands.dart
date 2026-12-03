import 'package:sumi/src/input/read_only_keys.dart';

// The editing half of B.9.3's command table: what each editing command
// does to the text, as the routing (key_router.dart) names it. The
// routing maps keys (Linux, Windows; the Mac's own keys of step 3) and
// AppKit selectors (macOS editable) to these commands; this file runs
// them through part A's pure commands (A.13.1), the kill buffer and the
// controller's clipboard. Frozen at S4 as a signature; S4's lane (c)
// fills `runEdit`.

/// An editing command of B.9.3, by what it does. Moves are not here: they
/// are the caret moves of `caret_moves.dart`, by selector name.
enum EditCommand {
  /// Delete one grapheme back, or the selection; in leading spaces of a
  /// spaces file back to the previous indent stop (A.13.1); Backspace on
  /// the row after a fold opens it and deletes nothing (B.8.4).
  /// `deleteBackward:`, ⌫, ⌃H; Backspace on Linux and Windows.
  deleteBackward,

  /// Delete one grapheme forward, or the selection; Delete at a folded
  /// header's end opens the fold and deletes nothing (B.8.4).
  /// `deleteForward:`, ⌦, ⌃D; Delete on Linux and Windows.
  deleteForward,

  /// Drop the last component of the previous character (が → か, A's
  /// `deleteBy(component)`). `deleteBackwardByDecomposingPreviousCharacter:`,
  /// ⌃⌫.
  deleteDecomposing,

  /// Delete a word back (part A's word rule). `deleteWordBackward:`, ⌥⌫;
  /// Ctrl+Backspace on Linux and Windows.
  deleteWordBackward,

  /// Delete a word forward. `deleteWordForward:`, ⌥⌦; Ctrl+Delete on Linux
  /// and Windows.
  deleteWordForward,

  /// Delete to the logical line's start (A's `deleteToLineEdge`; today's
  /// line delete back, P1). `deleteToBeginningOfLine:`, ⌘⌫;
  /// Ctrl+Shift+Backspace on Linux and Windows.
  deleteToLineStart,

  /// Delete to the logical line's end (A's `deleteToLineEdge`; today's
  /// line delete forward, P1). ⌘⌦ (no Dict binding); Ctrl+Shift+Delete on
  /// Linux and Windows.
  deleteToLineEnd,

  /// Kill to the line's end, or the break at its end, into the kill buffer
  /// (A's `killToLineEnd`); the clipboard is untouched. ⌃K,
  /// `deleteToEndOfParagraph:`.
  kill,

  /// Insert the kill buffer (A's `yank`). ⌃Y, `yank:`.
  yank,

  /// Swap the graphemes around the caret (A's `transpose`). ⌃T,
  /// `transpose:`.
  transpose,

  /// Insert a break after the caret, the caret staying before it (A's
  /// `openLine`). ⌃O, or the selector pair `insertNewlineIgnoringFieldEditor:`
  /// + `moveBackward:`.
  openLine,

  /// Newline with indent (A's `insertNewlineAndIndent`); at a folded
  /// header's end the fold opens first (B-D9). `insertNewline:`, ⌥⏎, ⌃⏎,
  /// `insertNewlineIgnoringFieldEditor:`, `insertLineBreak:`.
  newline,

  /// Indent: a tab or the indent unit at the caret, or every selected line
  /// (A's `indentLines`). ⇥, `insertTab:`; Tab on Linux and Windows.
  indent,

  /// Outdent the caret's or selected lines (A's `outdentLines`). ⇧⇥,
  /// `insertBacktab:`; Shift+Tab on Linux and Windows.
  outdent,

  /// Insert one literal tab, whatever the indent unit. ⌥⇥.
  literalTab,

  /// Toggle a line comment with the language profile's token (A's
  /// `toggleLineComment`). ⌘/, Ctrl+/.
  toggleComment,

  /// Move the caret's or selected lines up (A's `moveLines`, P1). ⌥↑
  /// (macOS editable), Alt+↑.
  moveLinesUp,

  /// Move them down. ⌥↓ (macOS editable), Alt+↓.
  moveLinesDown,

  /// Undo one step; nothing while composing (A.7.1). ⌘Z, Ctrl+Z.
  undo,

  /// Redo one step. ⇧⌘Z, Ctrl+Shift+Z, Ctrl+Y.
  redo,

  /// Cut the selection (the controller's `cut`). ⌘X, Ctrl+X, Shift+Delete.
  cut,

  /// Paste the clipboard (the controller's `paste`). ⌘V, Ctrl+V,
  /// Shift+Insert.
  paste,
}

/// Runs [command] on [inputs]' controller: one transaction through part
/// A's command, refused (false) when the view is read-only or an input
/// method is composing, true when the command was the editor's to take
/// (it may change nothing, as Backspace at the document's start). Every
/// command reveals the caret (A.13.1's `scrollIntoView`), and the
/// clipboard ones return before their clipboard call completes.
bool runEdit(KeyInputs inputs, EditCommand command) => false;
