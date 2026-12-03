import 'package:flutter/widgets.dart';

/// The editor's own commands a host may rebind (B.9.3). Moves and edits
/// that follow the platform's text-field keys are not here: they keep
/// the platform's table.
enum CodeKey {
  /// Indent the caret's or selected lines (⇥).
  indent,

  /// Outdent them (⇧⇥).
  outdent,

  /// Toggle a line comment (⌘/, Ctrl+/).
  toggleComment,

  /// Ask the host for a line to go to (⌃G, Ctrl+Shift+G).
  goToLine,

  /// Fold the innermost range at the caret (⌥⌘[, Ctrl+-).
  fold,

  /// Unfold at the caret (⌥⌘], Ctrl+=).
  unfold,

  /// Undo (⌘Z, Ctrl+Z).
  undo,

  /// Redo (⇧⌘Z, Ctrl+Shift+Z and Ctrl+Y).
  redo,

  /// Select all (⌘A, Ctrl+A).
  selectAll,

  /// Copy (⌘C, Ctrl+C and Ctrl+Insert).
  copy,

  /// Cut (⌘X, Ctrl+X and Shift+Delete).
  cut,

  /// Paste (⌘V, Ctrl+V and Shift+Insert).
  paste,

  /// Move the caret's or selected lines up (⌥↑, Alt+↑; today's line move).
  moveLineUp,

  /// Move them down (⌥↓, Alt+↓).
  moveLineDown,

  /// Delete to the logical line's start (⌘⌫, Ctrl+Shift+Backspace).
  deleteToLineStart,

  /// Delete to the logical line's end (⌘⌦, Ctrl+Shift+Delete).
  deleteToLineEnd,
}

/// The editor's own bindings, by what they do (B.9.3). The defaults are
/// B.9.3's tables for `defaultTargetPlatform`; [overrides] replaces a
/// command's activators, and a null list unbinds it. A new object never
/// lays out or paints anything (B.12.1).
@immutable
final class CodeTextKeys {
  /// Bindings with the given changes from the defaults.
  const new({this.overrides = const {}, this.passThrough, this.tooltipFor});

  /// A command's activators instead of its default ones; null unbinds it.
  final Map<CodeKey, List<ShortcutActivator>?> overrides;

  /// Keys the host owns (the app passes its own keys, less those a text
  /// field keeps): checked after the composing guard, before the editor's
  /// own commands (B.9.2 step 2), and passed to the ancestors when true.
  final bool Function(KeyEvent event)? passThrough;

  /// Words for the fold column's tooltips with their key ("Fold ⌥⌘[").
  final String Function(CodeKey key, String words)? tooltipFor;
}
