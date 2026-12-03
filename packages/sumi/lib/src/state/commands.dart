import 'package:sumi/src/state/indent.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/words/script_words.dart';
import 'package:sumi/src/words/word_breaker.dart';

/// A command: a transaction from a state, or null when it does nothing
/// (A.13.1). Every command's transaction is one undo step by A.7.1's
/// family rules, has `scrollIntoView: true`, and is refused by `CodeModel`
/// when read-only.
typedef Command = Transaction? Function(CodeState state);

/// Units moves and deletes go by.
enum Unit {
  /// One grapheme cluster.
  grapheme,

  /// One code point of a decomposed cluster (⌃⌫).
  component,

  /// A word run (A.10).
  word,

  /// To the logical line's start or end.
  line,

  /// To the document's start or end.
  document,
}

/// Replaces the selection with [text] (its `\r\n`, lone `\r` and `\n` each
/// one break with the dominant ending, A.5); the caret after it.
Transaction insertText(
  CodeState s,
  String text, {
  EditEvent event = EditEvent.type,
}) => throw UnimplementedError();

/// Deletes the selection, or one [unit] back or [forward]. By grapheme it
/// removes a whole cluster either way; backward with
/// `indent: IndentUnit.spaces(n)` and only spaces before the caret on its
/// line, it deletes back to the previous multiple of n columns. By
/// component (⌃⌫): canonically decomposes the previous cluster, drops its
/// last code point and recomposes the rest (a cluster with nothing to
/// decompose goes whole). Events `deleteBack`, `deleteForward`,
/// `deleteWord` or `deleteLine` by unit. Null when nothing is deleted.
Transaction? deleteBy(
  CodeState s,
  Unit unit, {
  required bool forward,
  WordBreaker words = const ScriptWords(),
  IndentUnit? indent,
}) => throw UnimplementedError();

/// Moves the caret one [unit] back or [forward] (a line moves to the
/// logical line's start or end; visual rows are Part B's), extending the
/// selection when [extend]. A `select` transaction; null when nothing
/// moves. A long line is read by chunks, never joined.
Transaction? moveBy(
  CodeState s,
  Unit unit, {
  required bool forward,
  bool extend = false,
  WordBreaker words = const ScriptWords(),
}) => throw UnimplementedError();

/// Selects the whole document.
Transaction? selectAll(CodeState s) => throw UnimplementedError();

/// Selects the word or run at [offset] (a double-click).
Transaction? selectWordAt(
  CodeState s,
  int offset, {
  WordBreaker words = const ScriptWords(),
}) => throw UnimplementedError();

/// Selects line [line] with its break (a triple-click).
Transaction? selectLineAt(CodeState s, int line) => throw UnimplementedError();

/// Return (T5): the selection becomes a break; the new line starts with
/// the leading whitespace of the selection's first line cut at the caret;
/// between an adjacent opener and closer (`{}`, `()`, `[]`) one more unit
/// goes on a middle line, the closer on its own line at the old indent and
/// the caret after the extra unit. The break takes the split line's ending
/// (`dominantEnding` when it is `none`, A.5). No extra indent after a lone
/// opener (O2). Event `newline`; null while composing. [indent] is the
/// extra unit (T5's `insertNewlineAndIndent(state, unit)`; A.13.1's
/// signature names none).
Transaction? insertNewlineAndIndent(
  CodeState s, {
  required IndentUnit indent,
}) => throw UnimplementedError();

/// Tab (T3): a collapsed caret, or a selection inside one line that is not
/// the whole line, becomes one tab or [unit] with the caret after it;
/// otherwise each covered line gets one [unit] at its start, a last line
/// the selection reaches only at column 0 left out, and the selection's
/// offsets on those lines move with them. Event `type` for the one-caret
/// case, `indent` otherwise.
Transaction? indentLines(CodeState s, IndentUnit unit) =>
    throw UnimplementedError();

/// ⇧Tab (T4): per covered line one leading tab, or else up to n spaces for
/// `IndentUnit.spaces(n)`, or up to [tabSize] spaces for
/// `IndentUnit.tabs()`; offsets move back, never below the line's start.
/// Event `outdent`; null when no line changes.
Transaction? outdentLines(
  CodeState s,
  IndentUnit unit, {
  required int tabSize,
}) => throw UnimplementedError();

/// ⌃T: swaps the graphemes around the caret (`api`, its own step).
Transaction? transpose(CodeState s) => throw UnimplementedError();

/// ⌃K: removes to the line's end, or the break when the caret is at the
/// end, and returns that text for the kill buffer (`deleteLine`).
({Transaction tr, String killed})? killToLineEnd(CodeState s) =>
    throw UnimplementedError();

/// ⌃Y: inserts [killed] (`paste`, breaks per A.5).
Transaction? yank(CodeState s, String killed) => throw UnimplementedError();

/// ⌃O: inserts a break after the caret with the split line's ending
/// (`dominantEnding` on the last line, A.5) and leaves the caret before it
/// (`newline`).
Transaction? openLine(CodeState s) => throw UnimplementedError();

/// Built at S4 (P1): the lines the selection covers swap with the line
/// above (below) as one `moveLines` transaction; the selection moves with
/// them; null at the document's first (last) line. Each moved line keeps
/// its ending, except that the line which becomes the document's last
/// takes `none` and the one that stops being last takes `dominantEnding`.
Transaction? moveLines(CodeState s, {required bool up}) =>
    throw UnimplementedError();

/// Built at S4 (P1): with a selection deletes it; at the logical line's
/// start (end) deletes one grapheme back (forward), joining lines; else
/// deletes from the caret to the logical line's start (end). A
/// `deleteLine` event.
Transaction? deleteToLineEdge(CodeState s, {required bool forward}) =>
    throw UnimplementedError();
