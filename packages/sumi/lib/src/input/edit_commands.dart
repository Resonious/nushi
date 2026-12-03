import 'dart:async';

import 'package:sumi/src/fold/fold_range.dart';
import 'package:sumi/src/fold/folded_block.dart';
import 'package:sumi/src/fold/profiles.dart';
import 'package:sumi/src/input/fold_moves.dart';
import 'package:sumi/src/input/kill_buffer.dart';
import 'package:sumi/src/input/read_only_keys.dart';
import 'package:sumi/src/state/commands.dart';
import 'package:sumi/src/state/comment.dart';
import 'package:sumi/src/state/indent.dart';
import 'package:sumi/src/state/line_move.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/widget/controller.dart';

// The editing half of B.9.3's command table: what each editing command
// does to the text, as the routing (key_router.dart) names it. The
// routing maps keys (Linux, Windows; the Mac's own keys of step 3) and
// AppKit selectors (macOS editable) to these commands; this file runs
// them through part A's pure commands (A.13.1), the kill buffer and the
// controller's clipboard. Each does work local to the caret's lines, so
// a key in a 300,000-line file or a 2 MB line costs what the core's
// command costs (K24).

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
bool runEdit(KeyInputs inputs, EditCommand command) {
  final c = inputs.controller;
  final model = modelOf(c);
  if (inputs.readOnly || readOnlyIn(c) || model.isComposing) return false;
  if (_opensFold(c, command)) return true;
  switch (command) {
    case EditCommand.undo:
      c.undo();
    case EditCommand.redo:
      c.redo();
    case EditCommand.cut:
      unawaited(c.cut());
    case EditCommand.paste:
      unawaited(c.paste());
    case EditCommand.moveLinesUp || EditCommand.moveLinesDown:
      _moveLines(model, up: command == EditCommand.moveLinesUp);
    case EditCommand.kill:
      final kill = killToLineEnd(model.state);
      // Kills in a row add up (NSTextView, Emacs): the state is still the
      // one the last kill left, so nothing came between.
      final more = identical(model.state, _lastKill[model]);
      if (kill != null && model.dispatch(kill.tr)) {
        KillBuffer.text = more ? KillBuffer.text + kill.killed : kill.killed;
        _lastKill[model] = model.state;
      }
    case _:
      model.run((s) => _transaction(model, s, command));
  }
  return true;
}

/// The state each model's last kill left: a kill from it adds to the
/// kill buffer.
final Expando<CodeState> _lastKill = Expando('last kill');

/// Backward deletes, those that reach back from a caret.
const Set<EditCommand> _back = {
  EditCommand.deleteBackward,
  EditCommand.deleteDecomposing,
  EditCommand.deleteWordBackward,
  EditCommand.deleteToLineStart,
};

/// Forward deletes, ⌃K among them.
const Set<EditCommand> _forward = {
  EditCommand.deleteForward,
  EditCommand.deleteWordForward,
  EditCommand.deleteToLineEnd,
  EditCommand.kill,
};

/// B.8.4: a delete from a caret at the start of the row after a fold, or
/// forward from a folded header's end, opens that fold and deletes
/// nothing on this press; the caret's row keeps its place on screen.
bool _opensFold(CodeTextController c, EditCommand command) {
  final back = _back.contains(command);
  if (!back && !_forward.contains(command)) return false;
  final model = modelOf(c);
  final r = model.selection.primary;
  if (!r.isEmpty) return false;
  final header = foldAtDeleteEdge(model, r.head, forward: !back);
  if (header == null) return false;
  model.unfold(header);
  viewPlaceOf(c).holdRow(model.doc.lineAt(r.head));
  return true;
}

/// A line move (P1) that takes a folded block as one unit, as VS Code and
/// JetBrains do: the covered lines grow by each folded block headed in
/// them, the line they swap with grows to the whole folded block there,
/// and every folded block moved is folded again at its new place (the
/// move's one change would open it, A.8.5). O(lines covered × log F +
/// lines moved).
void _moveLines(CodeModel model, {required bool up}) {
  final doc = model.doc;
  final folds = model.folds;
  var (first, last) = coveredLines(doc, model.selection.primary.range);
  for (var line = first; line <= last; line++) {
    final block = folds.at(line);
    if (block == null) continue;
    if (block.lastHidden > last) last = block.lastHidden;
    line = block.lastHidden;
  }
  if (up ? first == 0 : last + 1 >= doc.lineCount) return;
  final other = up
      ? folds.hiding(first - 1)?.header ?? first - 1
      : folds.at(last + 1)?.lastHidden ?? last + 1;
  final (lo, hi) = up ? (other, last) : (first, other);
  final blocks = folds.blocksIn(lo, hi).toList();
  final tr = moveLineBlock(model.state, first, last, other);
  if (!model.dispatch(tr)) return;
  // Lines of the moved block go by the other span's length, the other
  // span's by the block's.
  final blockShift = up ? lo - first : hi - last;
  final otherShift = up ? last - first + 1 : first - last - 1;
  FoldRange moved(FoldedBlock b) {
    final inBlock = b.header >= first && b.header <= last;
    final shift = inBlock ? blockShift : otherShift;
    return FoldRange(b.header + shift, b.lastHidden + shift, b.kind);
  }

  model.refold(blocks.map(moved));
}

/// The core's transaction for [command] on [s] (A.13.1), with [model]'s
/// indent unit, tab size, word rule, language and kill buffer.
Transaction? _transaction(CodeModel model, CodeState s, EditCommand command) {
  final words = model.words;
  return switch (command) {
    EditCommand.deleteBackward => deleteBy(
      s,
      Unit.grapheme,
      forward: false,
      words: words,
      indent: model.indent,
    ),
    EditCommand.deleteForward => deleteBy(
      s,
      Unit.grapheme,
      forward: true,
      words: words,
    ),
    EditCommand.deleteDecomposing => deleteBy(
      s,
      Unit.component,
      forward: false,
      words: words,
    ),
    EditCommand.deleteWordBackward => deleteBy(
      s,
      Unit.word,
      forward: false,
      words: words,
    ),
    EditCommand.deleteWordForward => deleteBy(
      s,
      Unit.word,
      forward: true,
      words: words,
    ),
    EditCommand.deleteToLineStart => deleteToLineEdge(s, forward: false),
    EditCommand.deleteToLineEnd => deleteToLineEdge(s, forward: true),
    EditCommand.yank => yank(s, KillBuffer.text),
    EditCommand.transpose => transpose(s),
    EditCommand.openLine => openLine(s),
    EditCommand.newline => insertNewlineAndIndent(s, indent: model.indent),
    EditCommand.indent => indentLines(s, model.indent),
    EditCommand.outdent => outdentLines(
      s,
      model.indent,
      tabSize: model.tabSize,
    ),
    EditCommand.literalTab => insertText(s, '\t'),
    EditCommand.toggleComment => toggleLineComment(
      s,
      LanguageProfile.forLanguage(model.language),
    ),
    EditCommand.kill ||
    EditCommand.moveLinesUp ||
    EditCommand.moveLinesDown ||
    EditCommand.undo ||
    EditCommand.redo ||
    EditCommand.cut ||
    EditCommand.paste => null,
  };
}
